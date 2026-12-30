# frozen_string_literal: true

describe DiscourseAi::Agents::Tools::ListUserAccounts do
  fab!(:admin)
  fab!(:moderator)
  fab!(:user)

  before { enable_current_plugin }

  it "matches MCP for staff in a private conversation and refuses non-staff and shared conversations" do
    expect(described_class.name).to eq("discourse_list_users")

    private_ctx = private_conversation_context(moderator)
    expect(described_class.available_for_context?(private_ctx)).to eq(true)

    params = { query: "active", filter: user.username, limit: 10 }
    agent_result =
      described_class.new(
        params,
        bot_user: Discourse.system_user,
        llm: nil,
        context: private_ctx,
      ).invoke
    mcp_result =
      DiscourseMcp::Tools::ListUsers.call(
        arguments: params.stringify_keys,
        request_context:
          instance_double(
            DiscourseMcp::RequestContext,
            user: moderator,
            guardian: moderator.guardian,
          ),
      ).fetch(:structuredContent)

    expect(agent_result).to eq(mcp_result)
    expect(agent_result[:users].pluck(:id)).to include(user.id)

    shared_ctx =
      DiscourseAi::Agents::BotContext.new(
        user: moderator,
        topic: Fabricate(:topic, user: moderator),
      )
    expect(described_class.available_for_context?(shared_ctx)).to eq(false)
    expect(
      described_class.new(
        params,
        bot_user: Discourse.system_user,
        llm: nil,
        context: shared_ctx,
      ).invoke,
    ).to eq(
      status: "error",
      error: I18n.t("discourse_ai.ai_bot.mcp_tool.private_conversation_required"),
    )

    non_staff_ctx = private_conversation_context(user)
    expect(described_class.available_for_context?(non_staff_ctx)).to eq(false)
    expect(
      described_class.new(
        params,
        bot_user: Discourse.system_user,
        llm: nil,
        context: non_staff_ctx,
      ).invoke,
    ).to eq(
      status: "error",
      error: I18n.t("discourse_ai.ai_bot.list_user_accounts.errors.not_allowed"),
    )
  end

  it "logs email disclosures with the agent audit context" do
    result =
      described_class.new(
        { query: "active", filter: user.username, include_emails: true, limit: 10 },
        bot_user: Discourse.system_user,
        llm: nil,
        context: private_conversation_context(admin),
      ).invoke

    expect(result[:users].find { it[:id] == user.id }[:email]).to eq(user.email)
    expect(
      UserHistory.exists?(
        action: UserHistory.actions[:check_email],
        acting_user_id: admin.id,
        context: "AI agent user listing",
      ),
    ).to eq(true)
  end
end
