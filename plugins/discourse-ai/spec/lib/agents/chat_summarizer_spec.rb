# frozen_string_literal: true

RSpec.describe DiscourseAi::Agents::ChatSummarizer do
  subject(:agent) { described_class.new }

  it "is disabled as a chatbot by default and skips thinking" do
    expect(described_class.default_enabled).to eq(false)
    expect(agent.thinking_effort).to eq("none")
  end

  it "is registered as a built-in system agent" do
    expect(DiscourseAi::Agents::Agent.system_agents[described_class]).to eq(-43)
  end

  it "uses structured JSON summary output without topic citation links" do
    expect(agent.response_format).to eq([{ "key" => "summary", "type" => "string" }])
    expect(agent.system_prompt).not_to include("{resource_url}")
    expect(agent.system_prompt).to include(
      "Do NOT format usernames or message references as Markdown links",
    )
    expect(agent.examples.first.last).not_to include("{resource_url}")
  end
end
