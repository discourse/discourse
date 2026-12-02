# frozen_string_literal: true

RSpec.describe DiscourseAi::Agents::Tools::ListMcpActivity do
  fab!(:admin)
  fab!(:user)
  fab!(:client) do
    McpOauthClient.create!(
      client_id: "claude-desktop",
      name: "Claude",
      registration_type: "dcr",
      redirect_uris: ["https://claude.ai/callback"],
      metadata: {
      },
    )
  end

  def tool_for(parameters = {}, user: admin)
    described_class.new(
      parameters,
      bot_user: Discourse.system_user,
      llm: nil,
      context: DiscourseAi::Agents::BotContext.new(user:, messages: []),
    )
  end

  def log_tool_call(tool, occurred_at: 1.hour.ago, outcome: "success", by: admin)
    McpAuditLog.create!(
      occurred_at:,
      user_id: by.id,
      mcp_oauth_client_id: client.id,
      method: "tools/call",
      tool:,
      outcome:,
    )
  end

  before do
    enable_current_plugin
    SiteSetting.mcp_server_enabled = true
  end

  it "lists connected agents and the tools they called, newest first" do
    McpOauthAuthorization.create!(
      user: admin,
      client:,
      resource: "#{Discourse.base_url}/mcp",
      consented_at: 2.days.ago,
    )
    log_tool_call("discourse_create_category", occurred_at: 2.hours.ago)
    log_tool_call("discourse_update_site_setting", occurred_at: 1.hour.ago, outcome: "error")

    result = tool_for.invoke

    expect(result).to include(
      mcp_server_enabled: true,
      days: 30,
      url: "#{Discourse.base_url}/admin/config/mcp/activity",
      tool_calls: 2,
      failed_tool_calls: 1,
    )
    expect(result[:connections]).to contain_exactly(
      include(app: "Claude", username: admin.username),
    )
    expect(result[:activity].map { it.slice(:app, :username, :tool, :outcome) }).to eq(
      [
        {
          app: "Claude",
          username: admin.username,
          tool: "discourse_update_site_setting",
          outcome: "error",
        },
        {
          app: "Claude",
          username: admin.username,
          tool: "discourse_create_category",
          outcome: "success",
        },
      ],
    )
  end

  it "leaves out revoked connections and activity older than the requested days" do
    McpOauthAuthorization.create!(
      user: admin,
      client:,
      resource: "#{Discourse.base_url}/mcp",
      consented_at: 2.days.ago,
      status: "revoked",
      revoked_at: 1.day.ago,
    )
    log_tool_call("discourse_create_category", occurred_at: 10.days.ago)
    log_tool_call("discourse_create_tag", occurred_at: 1.hour.ago)

    result = tool_for({ days: 7 }).invoke

    expect(result[:connections]).to be_empty
    expect(result[:activity].map { it[:tool] }).to eq(["discourse_create_tag"])
  end

  it "caps the requested days" do
    expect(tool_for({ days: 1000 }).invoke[:days]).to eq(described_class::MAX_DAYS)
  end

  it "says when the MCP server is off" do
    SiteSetting.mcp_server_enabled = false

    expect(tool_for.invoke).to include(mcp_server_enabled: false, activity: [])
  end

  it "is only available to administrators" do
    log_tool_call("discourse_create_category")

    expect(tool_for(user:).invoke).to eq(
      status: "error",
      error: I18n.t("discourse_ai.ai_bot.list_mcp_activity.errors.not_allowed"),
    )
  end
end
