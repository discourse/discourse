# frozen_string_literal: true

describe DiscourseAi::Agents::Tools::CreateGroup do
  fab!(:admin)
  fab!(:approver, :admin)
  fab!(:moderator)
  fab!(:user)
  fab!(:other_user, :user)
  fab!(:ai_agent)
  fab!(:public_group) do
    Fabricate(:group, name: "public_team", public_admission: true, public_exit: true)
  end

  let(:create_tool) { DiscourseAi::Agents::Tools::CreateGroup }
  let(:update_tool) { DiscourseAi::Agents::Tools::UpdateGroup }
  let(:delete_tool) { DiscourseAi::Agents::Tools::DeleteGroup }
  let(:members_tool) { DiscourseAi::Agents::Tools::ManageGroupMembers }
  let(:invite_tool) { DiscourseAi::Agents::Tools::InviteGroupMembers }
  let(:owners_tool) { DiscourseAi::Agents::Tools::ManageGroupOwners }
  let(:membership_tool) { DiscourseAi::Agents::Tools::ManageGroupMembership }
  let(:request_tool) { DiscourseAi::Agents::Tools::HandleGroupMembershipRequest }

  def tool(klass, actor, parameters, reviewable_id: nil)
    context =
      if reviewable_id
        DiscourseAi::Agents::BotContext.new(user: actor, messages: [])
      else
        private_conversation_context(actor)
      end
    context.reviewable_id = reviewable_id
    klass.new(parameters, bot_user: Discourse.system_user, llm: nil, context:)
  end

  def approval(tool_name, parameters, reviewable_by_moderator: false)
    action =
      AiToolAction.create!(
        tool_name:,
        tool_parameters: parameters,
        ai_agent:,
        bot_user_id: Discourse.system_user.id,
      )
    ReviewableAiToolAction.needs_review!(
      target: action,
      created_by: Discourse.system_user,
      reviewable_by_moderator:,
    )
  end

  it "rejects invalid, unauthorized, or public-topic group writes before approval" do
    approval_tools = [
      create_tool,
      update_tool,
      delete_tool,
      members_tool,
      invite_tool,
      owners_tool,
      request_tool,
    ]
    expect(approval_tools.map(&:mandatory_approval?)).to all(eq(true))
    expect([create_tool, delete_tool, invite_tool].map(&:reviewable_by_moderator?)).to all(
      eq(false),
    )
    expect(delete_tool.signature.dig(:json_schema, "properties").keys).to eq(%w[group_id])
    expect(members_tool.signature.dig(:json_schema, "properties").keys).not_to include(
      "user_emails",
    )
    expect(owners_tool.signature.dig(:json_schema, "properties").keys).not_to include("user_emails")

    public_context =
      DiscourseAi::Agents::BotContext.new(user: admin, topic: Fabricate(:topic), messages: [])
    public_call =
      create_tool.new(
        { name: "public_group_test" },
        bot_user: Discourse.system_user,
        llm: nil,
        context: public_context,
      )

    rejected = [
      public_call,
      tool(create_tool, moderator, { name: "mod_group" }),
      tool(delete_tool, admin, { group_id: Group::AUTO_GROUPS[:staff] }),
      tool(update_tool, moderator, { group_id: public_group.id, full_name: "No Access" }),
      tool(members_tool, admin, { group_id: public_group.id, action: "add" }),
      tool(
        request_tool,
        admin,
        { group_id: public_group.id, username: other_user.username, action: "approve" },
      ),
    ]

    expect(create_tool.available_for_context?(public_context)).to eq(false)
    expect(rejected.map { it.validation_error&.dig(:status) }).to all(eq("error"))
  end

  it "runs approved group management writes and direct self-membership in private conversations" do
    # self-membership runs directly for a regular user in a private conversation
    join_result = tool(membership_tool, user, { group_id: public_group.id, action: "join" }).invoke
    expect(join_result).to include(action: "join", changed: true, member: true)
    expect(public_group.users.exists?(id: user.id)).to eq(true)

    leave_result =
      tool(membership_tool, user, { group_id: public_group.id, action: "leave" }).invoke
    expect(leave_result).to include(action: "leave", changed: true, member: false)

    # approved create, update, members, owners, invite, handle request, delete
    create_review = approval(create_tool.name, { name: "team_alpha", full_name: "Team 猫 Alpha" })
    create_review.perform(approver, :approve)
    group = Group.find_by!(name: "team_alpha")

    expect(
      tool(update_tool, admin, { group_id: group.id, full_name: "Renamed" }).approval_parameters,
    ).to include({ label: "group", value: "team_alpha" })

    approval(update_tool.name, { group_id: group.id, full_name: "Team Beta" }).perform(
      approver,
      :approve,
    )
    expect(group.reload.full_name).to eq("Team Beta")

    approval(
      members_tool.name,
      { group_id: group.id, action: "add", usernames: [user.username] },
    ).perform(approver, :approve)
    expect(group.users.exists?(id: user.id)).to eq(true)

    approval(
      owners_tool.name,
      { group_id: group.id, action: "add", usernames: [user.username] },
    ).perform(approver, :approve)
    expect(group.group_users.find_by!(user:).owner).to eq(true)

    approval(invite_tool.name, { group_id: group.id, emails: [other_user.email] }).perform(
      approver,
      :approve,
    )
    expect(group.users.exists?(id: other_user.id)).to eq(true)

    requester = Fabricate(:user)
    GroupRequest.create!(group:, user: requester, reason: "Please add me")
    approval(
      request_tool.name,
      { group_id: group.id, username: requester.username, action: "approve" },
    ).perform(approver, :approve)
    expect(group.users.exists?(id: requester.id)).to eq(true)

    approval(delete_tool.name, { group_id: group.id }).perform(approver, :approve)
    expect(Group.exists?(id: group.id)).to eq(false)
  end
end
