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

  it "moves a post page's continuation to the last whole post the model receives" do
    posts =
      [1, 3, 7].map do |number|
        { id: number + 10, post_number: number, raw: numbered("Post #{number}", 190) }
      end
    page =
      DiscourseAi::Completions::PostPage.new(
        { posts:, meta: { has_more: false } },
        cursor: :next_post_number,
      )

    capped = guard.cap([page.to_json], post_pages: [page]).first
    result = JSON.parse(capped, symbolize_names: true)

    expect(tokenizer.size(capped)).to be <= result_limit
    expect(result[:posts].pluck(:post_number)).to eq([1, 3])
    expect(result[:posts].pluck(:raw)).to eq(posts.first(2).pluck(:raw))
    expect(result[:meta]).to include(returned: 2, has_more: true, next_post_number: 4)
  end

  it "identifies the post to read separately when no whole post fits" do
    page =
      DiscourseAi::Completions::PostPage.new(
        {
          posts: [{ id: 11, post_number: 1, raw: numbered("Long post", 1500) }],
          meta: {
            has_more: false,
          },
        },
        cursor: :next_post_number,
      )

    capped = guard.cap([page.to_json], post_pages: [page]).first

    expect(JSON.parse(capped)).to eq(
      "error" => I18n.t("discourse_ai.ai_bot.topic_read.result_too_large"),
      "post_id" => 11,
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
