# frozen_string_literal: true

RSpec.describe DiscourseAi::Completions::ToolResultGuard do
  fab!(:model) { Fabricate(:llm_model, max_prompt_tokens: 16_000, max_output_tokens: 2000) }

  let(:guard) { described_class.new(model.to_llm) }
  let(:tokenizer) { model.tokenizer_class }
  let(:input_budget) do
    probe = DiscourseAi::Completions::Prompt.new(messages: [{ type: :user, content: "." }])
    model.to_llm.prompt_capacity(probe)[1]
  end
  let(:result_limit) { (input_budget * described_class::RESULT_SHARE).floor }
  let(:batch_limit) { (input_budget * described_class::BATCH_SHARE).floor }

  before { enable_current_plugin }

  def numbered(prefix, count)
    (1..count).map { |index| "#{prefix} #{index}." }.join(" ")
  end

  it "leaves results within their share untouched" do
    results = ["ok", { rows: [1, 2, 3] }.to_json]

    expect(guard.cap(results)).to eq(results)
  end

  it "uses a producer's own cut only when it fits, and cuts in the middle otherwise" do
    text = numbered("Row", 6000)
    clean = "Rows 1 to 10 only"
    refits = { 0 => clean, 1 => text }

    capped = guard.cap([text, text], refit: ->(index, _fits) { refits[index] })

    expect(capped.first).to eq(clean)
    expect(capped.last).to include("characters omitted")

    # tools fall back to this when nothing fits; it must fit even the smallest share
    no_room = DiscourseAi::Agents::Tools::McpTool::NO_ROOM.to_json
    crowded = Array.new(400) { |index| numbered("Item #{index}", 50) }
    expect(guard.cap(crowded, refit: ->(_index, _fits) { no_room })).to all(eq(no_room))
  end

  it "keeps a long but token-cheap result that fits" do
    table = Array.new(900) { |index| "#{index}#{" " * 60}|" }.join("\n")
    expect(table.length).to be > result_limit * 16
    expect(tokenizer.size(table)).to be < result_limit

    expect(guard.cap([table])).to eq([table])
  end

  it "caps one result to a quarter of the input budget, keeping its head and tail" do
    text = numbered("Row", 6000)

    capped = guard.cap([text]).first

    expect(tokenizer.size(capped)).to be <= result_limit
    expect(capped).to start_with("Row 1. Row 2.")
    expect(capped).to end_with("Row 5999. Row 6000.")
    head, tail = capped.split(/\n\[….*?\]\n/)
    expect(capped[/… (\d+) characters omitted/, 1].to_i).to eq(
      text.length - head.length - tail.length,
    )
  end

  it "never lets a single result exceed the absolute cap on large windows" do
    model.update!(max_prompt_tokens: 1_000_000, max_output_tokens: 8000)

    capped = guard.cap([numbered("Row", 40_000)]).first

    expect(tokenizer.size(capped)).to be <= described_class::MAX_RESULT_TOKENS
  end

  it "shares half the input budget across a batch, shrinking only the largest results" do
    small = Array.new(20) { |index| "small result #{index}" }
    large = Array.new(5) { |index| numbered("Large #{index} row", 1500) }
    results = small.zip(large).flatten.compact

    capped = guard.cap(results)

    expect(capped.select { |text| text.start_with?("small") }).to eq(small)
    capped_large = capped.select { |text| text.start_with?("Large") }
    expect(capped_large.map { |text| text[/\ALarge \d/] }).to eq(
      large.map { |text| text[/\ALarge \d/] },
    )
    expect(capped_large).to all(include("characters omitted"))
    expect(capped.sum { |text| tokenizer.size(text) }).to be <= batch_limit
    sizes = capped_large.map { |text| tokenizer.size(text) }
    expect(sizes.max - sizes.min).to be < 20
  end

  it "never replaces a result with a notice longer than the result" do
    results = Array.new(400) { |index| numbered("Item #{index}", 50) } + ["tiny"]

    capped = guard.cap(results)

    expect(capped.length).to eq(401)
    expect(capped.first(400)).to all(match(/characters omitted/))
    expect(capped.last).to eq("tiny")
  end

  it "bounds huge results without tokenizing them in full" do
    text = numbered("Row", 400_000)
    allow(tokenizer).to receive(:encode).and_call_original

    capped = guard.cap([text]).first

    expect(tokenizer).not_to have_received(:encode).with(text)
    expect(tokenizer.size(capped)).to be <= result_limit
  end

  it "reports what capping would leave for work accounting" do
    expect(guard.capped_size("four token text")).to eq(tokenizer.size("four token text"))
    expect(guard.capped_size(numbered("Row", 6000))).to eq(result_limit + 1)
  end
end
