# frozen_string_literal: true

describe DiscourseAi::AiBot::PostReplyBuffer do
  it "keeps paragraph breaks between tool replies when discarding an incomplete answer" do
    post = +""
    forwarded = +""
    buffer =
      described_class.new(post, show_thinking: false, streaming: false) { |text| forwarded << text }
    buffer.append("A", nil, :custom_raw)
    buffer.append("B", nil, :custom_raw)
    buffer.append("Partial answer")
    buffer.finish(:incomplete)
    buffer.append("\n\nStopped")
    buffer.flush

    expect(post).to eq("A\n\nB\n\nStopped")
    expect(forwarded).to eq(post)
  end
end
