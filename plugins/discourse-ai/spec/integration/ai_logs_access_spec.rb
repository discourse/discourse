# frozen_string_literal: true

RSpec.describe "AI logs access" do
  fab!(:admin)
  fab!(:moderator)
  fab!(:user)
  fab!(:post)
  fab!(:log) do
    Fabricate(
      :ai_api_audit_log,
      topic: post.topic,
      post:,
      raw_request_payload: "sensitive request",
      raw_response_payload: "sensitive response",
    )
  end

  let(:index_path) { "/admin/plugins/discourse-ai/ai-logs.json" }

  before do |example|
    enable_current_plugin
    sign_in(admin) if !example.metadata[:anonymous]
  end

  def request_ai_logs_endpoint(endpoint, log, headers: {})
    case endpoint
    when :index
      get index_path, headers:
    when :new_logs
      get "/admin/plugins/discourse-ai/ai-logs/new.json", params: { since_id: 0 }, headers:
    when :show
      get "/admin/plugins/discourse-ai/ai-logs/#{log.id}.json", headers:
    when :retention
      put "/admin/plugins/discourse-ai/ai-logs/retention.json",
          params: {
            detailed_days: 30,
            summary_days: 180,
          },
          headers:
    end
  end

  it "denies anonymous users from every endpoint", :anonymous do
    %i[index show retention new_logs].each do |endpoint|
      request_ai_logs_endpoint(endpoint, log)
      expect(response.status).to eq(404),
      "expected #{endpoint} to be hidden from anonymous users, got #{response.status}"
      expect(response.body).not_to include("sensitive request", "sensitive response")
    end
  end

  it "denies regular users and moderators from every endpoint even when they can see the topic" do
    [user, moderator].each do |non_admin|
      sign_in(non_admin)

      %i[index show retention new_logs].each do |endpoint|
        request_ai_logs_endpoint(endpoint, log)
        expect(response.status).to eq(404),
        "expected #{endpoint} to be hidden from #{non_admin.username}"
      end
    end
  end

  it "denies non-admin API keys from every endpoint", :anonymous do
    api_key = Fabricate(:api_key, user:)
    headers = { "Api-Key" => api_key.key, "Api-Username" => user.username }

    %i[index show retention new_logs].each do |endpoint|
      request_ai_logs_endpoint(endpoint, log, headers:)
      expect(response.status).to eq(404),
      "expected #{endpoint} to be hidden from a non-admin API key"
    end
  end

  it "keeps every endpoint unavailable when the plugin is disabled" do
    SiteSetting.discourse_ai_enabled = false

    %i[index show retention new_logs].each do |endpoint|
      request_ai_logs_endpoint(endpoint, log)
      expect(response.status).to eq(404), "expected #{endpoint} to require the enabled plugin"
    end
  end
end
