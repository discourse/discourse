# frozen_string_literal: true

describe DiscourseAi::Agents::Tools::ListReviewables do
  fab!(:moderator)
  fab!(:regular_user, :user)
  fab!(:post)
  fab!(:flagged_reviewable) do
    Fabricate(:reviewable_flagged_post, target: post, created_by: regular_user)
  end

  before { enable_current_plugin }

  def invoke_tool(params = {}, context: private_conversation_context(moderator))
    described_class.new(params, bot_user: Discourse.system_user, llm: nil, context:).invoke
  end

  it "matches MCP for a moderator in a private conversation, excludes PM reviewables, and keeps legacy resolution" do
    expect(described_class.name).to eq("discourse_list_reviewables")
    expect(described_class::LEGACY_NAME).to eq("list_reviewables")

    pm_topic = Fabricate(:private_message_topic, user: regular_user)
    pm_post = Fabricate(:post, topic: pm_topic, user: regular_user)
    Fabricate(:reviewable_flagged_post, target: pm_post, created_by: regular_user)

    private_ctx = private_conversation_context(moderator)
    expect(described_class.available_for_context?(private_ctx)).to eq(true)

    tool = described_class.new({}, bot_user: Discourse.system_user, llm: nil, context: private_ctx)
    expect(tool.details).to eq(
      I18n.t("discourse_ai.ai_bot.tool_description.list_reviewables", type: "all"),
    )

    agent_result = tool.invoke
    mcp_result =
      DiscourseMcp::Tools::ListReviewables.call(
        arguments: {
        },
        request_context:
          instance_double(
            DiscourseMcp::RequestContext,
            user: moderator,
            guardian: moderator.guardian,
            has_scopes?: false,
          ),
      ).fetch(:structuredContent)

    expect(agent_result).to eq(mcp_result)
    expect(agent_result[:reviewables].pluck(:id)).to eq([flagged_reviewable.id])

    action = AiToolAction.new(tool_name: "list_reviewables")
    expect(action.tool_class).to eq(described_class)
  end

  it "refuses shared conversations and users without review queue access" do
    shared_ctx =
      DiscourseAi::Agents::BotContext.new(
        user: moderator,
        topic: Fabricate(:topic, user: moderator),
      )
    expect(described_class.available_for_context?(shared_ctx)).to eq(false)
    expect(invoke_tool({}, context: shared_ctx)).to eq(
      status: "error",
      error: I18n.t("discourse_ai.ai_bot.mcp_tool.private_conversation_required"),
    )

    non_staff_ctx = private_conversation_context(regular_user)
    expect(described_class.available_for_context?(non_staff_ctx)).to eq(false)
    expect(invoke_tool({}, context: non_staff_ctx)).to eq(
      status: "error",
      error: I18n.t("discourse_ai.ai_bot.review_queue.errors.not_allowed"),
    )
  end

  it "returns an error for invalid filters" do
    expect(invoke_tool({ type: "InvalidType" })[:status]).to eq("error")
    expect(invoke_tool({ status: "bogus" })[:status]).to eq("error")
  end
end
