# frozen_string_literal: true

RSpec.describe DiscourseAi::MultisiteHash do
  it "loads fresh values when the process changes" do
    cache = described_class.new("process_cache")
    cache[:agent] = "old value"

    allow(Process).to receive(:pid).and_return(Process.pid + 1)

    expect(cache.fetch(:agent) { "current value" }).to eq("current value")
  end
end
