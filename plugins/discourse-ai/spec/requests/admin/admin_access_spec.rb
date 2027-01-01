# frozen_string_literal: true

RSpec.describe "Discourse AI admin pages access" do
  fab!(:admin)
  fab!(:moderator)

  let(:endpoints) do
    %w[
      ai-features
      ai-usage-report
      ai-llms
      ai-decision-models
      ai-embeddings
      ai-secrets
      ai-agents
      ai-tools
      ai-mcp-servers
      ai-spam
      ai-concepts
      ai-translations
      ai-logs
    ].map { |path| "/admin/plugins/discourse-ai/#{path}.json" }
  end

  before { enable_current_plugin }

  # parity: plugin-ai.access.admin-only
  it "serves every admin tab's data to admins" do
    sign_in(admin)

    endpoints.each do |endpoint|
      get endpoint
      expect(response.status).to eq(200), "expected 200 for #{endpoint}, got #{response.status}"
    end
  end

  # parity: plugin-ai.access.moderator
  it "hides every admin tab's data from moderators" do
    sign_in(moderator)

    endpoints.each do |endpoint|
      get endpoint
      expect(response.status).to eq(404), "expected 404 for #{endpoint}, got #{response.status}"
    end
  end

  # parity: plugin-ai.access.anonymous
  it "hides every admin tab's data from anonymous users" do
    endpoints.each do |endpoint|
      get endpoint
      expect(response.status).to eq(404), "expected 404 for #{endpoint}, got #{response.status}"
    end
  end
end
