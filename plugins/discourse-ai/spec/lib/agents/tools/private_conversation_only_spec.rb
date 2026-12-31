# frozen_string_literal: true

describe DiscourseAi::Agents::Tools::PrivateConversationOnly do
  fab!(:admin)

  before { enable_current_plugin }

  def list_reports(context)
    DiscourseAi::Agents::Tools::ListReports.new(
      {},
      bot_user: Discourse.system_user,
      llm: nil,
      context:,
    )
  end

  it "gives an admin staff data only where no one else reads the reply" do
    private_context = private_conversation_context(admin)
    public_context =
      DiscourseAi::Agents::BotContext.new(
        user: admin,
        topic: Fabricate(:topic, user: admin),
        messages: [],
      )

    expect(DiscourseAi::Agents::Tools::ListReports.available_for_context?(private_context)).to eq(
      true,
    )
    expect(list_reports(private_context).invoke[:reports]).to be_present

    expect(DiscourseAi::Agents::Tools::ListReports.available_for_context?(public_context)).to eq(
      false,
    )
    expect(list_reports(public_context).invoke).to eq(
      status: "error",
      error: I18n.t("discourse_ai.ai_bot.mcp_tool.private_conversation_required"),
    )

    # a run with no conversation, such as a Workflows node, counts as shared
    no_conversation = DiscourseAi::Agents::BotContext.new(user: admin, messages: [])
    expect(DiscourseAi::Agents::Tools::ListReports.available_for_context?(no_conversation)).to eq(
      false,
    )
    # tools use context.user.guardian, which needs this check to run before them
    # a context normally takes its user from its topic or post; a missing user is refused
    expect(list_reports(DiscourseAi::Agents::BotContext.new(messages: [])).invoke).to eq(
      status: "error",
      error: I18n.t("discourse_ai.ai_bot.mcp_tool.private_conversation_required"),
    )
  end

  it "looks up the audience once while choosing tools, and again when a tool runs" do
    tools = [
      DiscourseAi::Agents::Tools::ListReports,
      DiscourseAi::Agents::Tools::ListThemes,
      DiscourseAi::Agents::Tools::ListWebhooks,
    ]
    one_tool_context = private_conversation_context(admin)
    context = private_conversation_context(admin)

    one_tool = track_sql_queries { tools.first.available_for_context?(one_tool_context) }
    visible = nil
    all_tools = track_sql_queries { visible = tools.map { it.available_for_context?(context) } }
    expect(visible).to eq([true, true, true])
    expect(all_tools.size).to eq(one_tool.size)

    TopicAllowedUser.create!(topic_id: context.topic_id, user: Fabricate(:user))
    expect(list_reports(context).invoke).to eq(
      status: "error",
      error: I18n.t("discourse_ai.ai_bot.mcp_tool.private_conversation_required"),
    )
  end

  it "hides every shared tool that is not a forum read from an admin in a public topic" do
    public_context =
      DiscourseAi::Agents::BotContext.new(
        user: admin,
        topic: Fabricate(:topic, user: admin),
        messages: [],
      )
    # public profile data, and public writes
    allowed = %w[
      DiscourseAi::Agents::Tools::GetCurrentUser
      DiscourseAi::Agents::Tools::CreateCategory
      DiscourseAi::Agents::Tools::EditCategory
      DiscourseAi::Agents::Tools::CloseTopic
      DiscourseAi::Agents::Tools::EditPost
      DiscourseAi::Agents::Tools::SetTopicPin
      DiscourseAi::Agents::Tools::CreateTopic
      DiscourseAi::Agents::Tools::CreatePost
      DiscourseAi::Agents::Tools::UpdateTopic
      DiscourseAi::Agents::Tools::SetPostDeleted
    ]
    if defined?(::DiscourseSolved) && DiscourseAi::Agents::Tools::MarkAsSolved.available_on_site?
      allowed << "DiscourseAi::Agents::Tools::MarkAsSolved"
    end
    if defined?(::DiscourseReactions) &&
         DiscourseReactions::AgentTools::SetPostReaction.available_on_site?
      allowed << "DiscourseReactions::AgentTools::SetPostReaction"
    end

    visible =
      DiscourseAi::Agents::Agent
        .all_available_tools
        .select { |tool| tool <= DiscourseAi::Agents::Tools::McpTool }
        .reject { |tool| tool <= DiscourseAi::Agents::Tools::ForumRead }
        .select { |tool| tool.available_for_context?(public_context) }

    expect(visible.map(&:to_s)).to contain_exactly(*allowed)
  end

  it "hides the agent-only admin setting reads from an admin in a public topic" do
    public_context =
      DiscourseAi::Agents::BotContext.new(
        user: admin,
        topic: Fabricate(:topic, user: admin),
        messages: [],
      )
    tools = [
      DiscourseAi::Agents::Tools::ReadSiteSetting,
      DiscourseAi::Agents::Tools::ListUpcomingChanges,
    ]

    expect(tools.map { |tool| tool.available_for_context?(public_context) }).to eq([false, false])
    read_setting =
      DiscourseAi::Agents::Tools::ReadSiteSetting.new(
        { setting_name: "title" },
        bot_user: Discourse.system_user,
        llm: nil,
        context: public_context,
      )
    expect(read_setting.invoke).to eq(
      status: "error",
      error: I18n.t("discourse_ai.ai_bot.mcp_tool.private_conversation_required"),
    )
  end
end
