# frozen_string_literal: true

RSpec.describe DiscourseAi::Agents::Tools do
  fab!(:user, :admin)
  fab!(:topic) { Fabricate(:private_message_topic, user:, recipient: Discourse.system_user) }
  fab!(:llm_model)

  let(:context) { DiscourseAi::Agents::BotContext.new(topic:, user:, guardian: user.guardian) }
  let(:llm) { DiscourseAi::Completions::Llm.proxy(llm_model) }

  def build_tool(tool_class, parameters = {}, options: {})
    tool_class.new(
      parameters,
      agent_options: options,
      bot_user: Discourse.system_user,
      llm:,
      context:,
    )
  end

  it "requires approval for group admission settings while allowing ordinary edits" do
    group = Fabricate(:group)
    tool =
      build_tool(
        DiscourseAi::Agents::Tools::UpdateGroup,
        { group_id: group.id, public_admission: true },
      )

    expect(tool).to be_mandatory_approval
    expect(tool.invoke).to include(
      error: I18n.t("discourse_ai.ai_bot.community_tools.group_privilege_approval_required"),
    )
    expect(group.reload).not_to be_public_admission

    tool.parameters = { group_id: group.id, full_name: "A new group name" }
    expect(tool).not_to be_mandatory_approval
    expect(tool.invoke).to include(updated_fields: ["full_name"])
  end

  it "requires approval before adding members to groups with category access" do
    group = Fabricate(:group)
    member = Fabricate(:user)
    tool =
      build_tool(
        DiscourseAi::Agents::Tools::ManageGroupMembers,
        { group_id: group.id, action: "add", user_ids: [member.id] },
      )

    expect(tool).not_to be_mandatory_approval
    Fabricate(:private_category, group:)

    expect(tool).to be_mandatory_approval
    expect(tool.invoke).to include(
      error: I18n.t("discourse_ai.ai_bot.community_tools.group_member_approval_required"),
    )
    expect(group.users).not_to exist(member.id)
  end

  it "requires approval to grant MCP access by approving a pending membership request" do
    group = Fabricate(:group)
    member = Fabricate(:user)
    request = group.group_requests.create!(user: member)
    tool =
      build_tool(
        DiscourseAi::Agents::Tools::HandleGroupMembershipRequest,
        { group_id: group.id, action: "approve", username: member.username },
      )

    expect(tool).not_to be_mandatory_approval
    McpGroupScope.create!(group:, scope: DiscourseMcp::INITIAL_SCOPE)

    expect(tool).to be_mandatory_approval
    expect(tool.invoke).to include(
      error: I18n.t("discourse_ai.ai_bot.community_tools.group_member_approval_required"),
    )
    expect(group.group_requests).to exist(request.id)
  end

  it "requires approval to add members when a group can do more with tags than everyone else" do
    group = Fabricate(:group)
    member = Fabricate(:user)
    everyone = Group::AUTO_GROUPS[:everyone]
    tags = Fabricate(:tag_group, permissions: { everyone => :readonly, group.id => :readonly })
    tool =
      build_tool(
        DiscourseAi::Agents::Tools::ManageGroupMembers,
        { group_id: group.id, action: "add", user_ids: [member.id] },
      )

    expect(tool).not_to be_mandatory_approval
    tags.update!(permissions: { everyone => :readonly, group.id => :full })

    expect(tool).to be_mandatory_approval
    expect(tool.invoke).to include(
      error: I18n.t("discourse_ai.ai_bot.community_tools.group_member_approval_required"),
    )
    expect(group.users).not_to exist(member.id)
  end

  it "requires a reason before proposing a group membership request" do
    group = Fabricate(:group)
    tool =
      build_tool(
        DiscourseAi::Agents::Tools::ManageGroupMembership,
        { group_id: group.id, action: "request", reason: " " },
      )

    expect(tool.validation_error).to include(
      error: I18n.t("mcp.errors.group_request_reason_required"),
    )
  end

  it "checks that a tag group update has a target and replacement fields before approval" do
    SiteSetting.tagging_enabled = true
    tag_group = Fabricate(:tag_group)
    tool = build_tool(DiscourseAi::Agents::Tools::UpdateTagGroup, { tag_group_id: tag_group.id })

    expect(tool.validation_error).to include(error: I18n.t("mcp.errors.tag_group_update_required"))

    tool.parameters = { tag_group_id: tag_group.id, name: "Renamed group" }
    tag_group.destroy!
    expect(tool.validation_error).to include(error: I18n.t("mcp.errors.tag_group_not_found"))
  end

  it "refuses credentials before creating a site setting approval" do
    tool =
      build_tool(
        DiscourseAi::Agents::Tools::UpdateSiteSetting,
        {
          setting: "invite_code",
          operation: "set",
          value: "synthetic-replacement-code",
          expected_current_value: "synthetic-current-code",
        },
      )

    expect(tool.validation_error).to eq(
      status: "error",
      error: I18n.t("mcp.errors.site_setting_sensitive"),
    )
  end

  it "pages the forum Hot ranking when global pins fill part of a page" do
    newest_pin = Fabricate(:topic, pinned_at: 1.hour.ago, pinned_globally: true)
    older_pin = Fabricate(:topic, pinned_at: 2.hours.ago, pinned_globally: true)
    hottest = Fabricate(:topic)
    other_hot = Fabricate(:topic)
    daily_top = Fabricate(:topic)
    TopTopic.create!(topic: daily_top, daily_score: 10)
    [hottest, other_hot, newest_pin, older_pin].each_with_index do |hot_topic, index|
      TopicHotScore.create!(topic_id: hot_topic.id, score: 10 - index)
    end
    tool = build_tool(DiscourseAi::Agents::Tools::FilterTopics, { view: "hot", per_page: 3 })

    result = tool.invoke
    expect(result.fetch(:results).pluck(:id)).to eq([newest_pin.id, older_pin.id, hottest.id])
    expect(result.fetch(:meta)).to include(top_period: nil, has_more: true)

    tool.parameters = { view: "hot", per_page: 3, page: 1 }
    result = tool.invoke
    expect(result.fetch(:results).pluck(:id)).to eq([other_hot.id])
    expect(result.fetch(:meta)).to include(has_more: false)
  end

  it "explains that an Agent review queue count takes no arguments" do
    tool = build_tool(DiscourseAi::Agents::Tools::GetReviewQueueCount, { username: user.username })

    expect(tool.invoke).to eq(
      status: "error",
      error: "The review queue count does not accept arguments.",
    )
  end

  it "rejects a saved tag group call once tagging is disabled" do
    SiteSetting.tagging_enabled = true
    Fabricate(:tag_group, name: "development")
    tool = build_tool(DiscourseAi::Agents::Tools::SearchTagGroups, { q: "development", limit: 1 })
    expect(tool.invoke).to include(results: [{ name: "development", tags: [] }], truncated: false)

    Fabricate(:tag_group, name: "development-tools")
    expect(tool.invoke).to include(results: [{ name: "development", tags: [] }], truncated: true)

    SiteSetting.tagging_enabled = false
    expect(tool.invoke).to include(status: "error")
  end

  it "rejects a date that would clear the requester's stored birthday" do
    birthday = Date.new(1990, 5, 7)
    user.update!(date_of_birth: birthday)
    arguments = { username: user.username, date_of_birth: "2024-02-30" }
    tool = build_tool(DiscourseAi::Agents::Tools::UpdateUser, arguments)

    expect(tool.invoke).to include(status: "error")
    expect(user.reload.date_of_birth).to eq(birthday)
  end

  it "blocks saved Data Explorer read and run calls after disabling the plugin" do
    SiteSetting.data_explorer_enabled = true
    query = Fabricate(:query, user:, sql: "SELECT 1 AS value")
    reader =
      build_tool(
        DiscourseDataExplorer::AiAgentTools::GetQuery,
        { id: query.id },
        options: {
          read_private: true,
        },
      )
    runner =
      build_tool(
        DiscourseDataExplorer::AiAgentTools::RunQuery,
        { id: query.id },
        options: {
          read_private: true,
        },
      )
    expect(reader.invoke).to include(id: query.id)

    SiteSetting.data_explorer_enabled = false
    expect(reader.invoke).to include(status: "error")
    expect(runner.invoke).to include(status: "error")
    expect(query.reload.last_run_at).to be_nil
  end

  it "rejects a proposal to send a DM when the chat tool does not allow it" do
    SiteSetting.chat_enabled = true
    SiteSetting.chat_allowed_groups = Group::AUTO_GROUPS[:everyone]
    channel = Fabricate(:direct_message_channel, users: [user, Fabricate(:user)])
    tool =
      build_tool(
        Chat::AiAgentTools::CreateChatMessage,
        { channel_id: channel.id, message: "Synthetic message" },
      )
    expect(tool.validation_error).to include(status: "error")
  end
end
