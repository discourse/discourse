# frozen_string_literal: true

RSpec.describe "AI › LLMs & usage Overview" do
  fab!(:admin)

  def summary
    get "/admin/feature-summaries/llms-and-usage.json"
    response.parsed_body
  end

  before do
    enable_current_plugin
    sign_in(admin)
  end

  it "is off until AI is on and has an LLM" do
    SiteSetting.discourse_ai_enabled = false
    LlmModel.delete_all

    expect(summary["status"]["state"]).to eq("off")
    expect(summary["checklist"].pluck("complete")).to eq([false, false])
  end

  it "counts the last 30 days of requests and tokens" do
    Fabricate(:llm_model)
    SiteSetting.discourse_ai_enabled = true
    Fabricate(:ai_api_audit_log, request_tokens: 10, response_tokens: 5, created_at: 1.day.ago)
    Fabricate(:ai_api_audit_log, request_tokens: 99, response_tokens: 1, created_at: 40.days.ago)

    expect(summary["status"]["state"]).to eq("on")
    expect(summary.dig("numbers", 0, "items").pluck("value")).to eq([LlmModel.count, 1, 15])
  end
end
