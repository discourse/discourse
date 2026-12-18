# frozen_string_literal: true

describe DiscourseAi::Agents::Tools::ListGroupMembershipRequests do
  fab!(:owner, :user)
  fab!(:member, :user)
  fab!(:group) { Fabricate(:group, visibility_level: Group.visibility_levels[:public]) }

  before do
    enable_current_plugin
    group.add_owner(owner)
    group.add(member)
    group.update!(allow_membership_requests: true)
  end

  def tool_for(user, name: group.name)
    described_class.new(
      { name: },
      bot_user: Discourse.system_user,
      llm: nil,
      context: DiscourseAi::Agents::BotContext.new(user:),
    )
  end

  it "lists membership requests for an owner and refuses a plain member" do
    request = Fabricate(:group_request, group:)

    expect(described_class.name).to eq("discourse_list_group_membership_requests")
    expect(
      described_class.available_for_context?(DiscourseAi::Agents::BotContext.new(user: owner)),
    ).to eq(true)
    expect(described_class.available_for_context?(DiscourseAi::Agents::BotContext.new)).to eq(false)
    expect(tool_for(owner).invoke[:requests]).to contain_exactly(
      include(username: request.user.username, reason: request.reason),
    )

    expect(tool_for(member).invoke).to eq(
      status: "error",
      error: I18n.t("discourse_ai.ai_bot.list_group_membership_requests.errors.not_allowed"),
    )
    expect(tool_for(owner, name: "no-such-group").invoke).to eq(
      status: "error",
      error: I18n.t("mcp.errors.group_not_found"),
    )
  end
end
