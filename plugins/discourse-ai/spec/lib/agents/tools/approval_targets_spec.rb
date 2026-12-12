# frozen_string_literal: true

RSpec.describe DiscourseAi::Agents::Tools::RequesterOwnedWriteTool do
  fab!(:admin)
  fab!(:recipient, :user)
  fab!(:request) { Fabricate(:private_message_post, user: admin, recipient: Discourse.system_user) }

  def proposal_for(tool_class, **params)
    tool =
      tool_class.new(
        params,
        context: DiscourseAi::Agents::BotContext.new(user: admin, post: request),
        bot_user: Discourse.system_user,
        llm: nil,
      )
    expect(tool.validation_error).to be_nil
    tool.parameters_for_approval
  end

  def run_approved(tool_class, params)
    context =
      DiscourseAi::Agents::BotContext.new(
        user: admin,
        post: request,
        feature_context: {
          approval_approver_id: admin.id,
        },
      )
    context.reviewable_id = 1
    tool_class.new(params, context:, bot_user: Discourse.system_user, llm: nil).invoke
  end

  it "activates the approved account after it changes its username" do
    inactive = Fabricate(:user, active: false)
    tool_class = DiscourseAi::Agents::Tools::ManageUserActivation
    params = proposal_for(tool_class, username: inactive.username, action: "activate")
    inactive.update!(username: "renamed_inactive")

    expect(run_approved(tool_class, params)).to include(success: true, username: inactive.username)
    expect(inactive.reload).to be_active
  end

  it "sends a message to the approved account after the username changes" do
    tool_class = DiscourseAi::Agents::Tools::CreatePrivateMessage
    params =
      proposal_for(
        tool_class,
        title: "A message for the approved recipient",
        raw: "This is a message to an account that changed its username.",
        usernames: [recipient.username, recipient.username.upcase],
      )
    recipient.update!(username: "renamed_pm_recipient")

    result = run_approved(tool_class, params)

    expect(Topic.find(result.fetch(:topic_id)).allowed_users).to contain_exactly(admin, recipient)
  end

  it "invites the approved account after the username changes" do
    tool_class = DiscourseAi::Agents::Tools::InviteToPrivateMessage
    params = proposal_for(tool_class, topic_id: request.topic_id, username: recipient.username)
    recipient.update!(username: "renamed_invitee")

    result = run_approved(tool_class, params)

    expect(result[:user]).to include(id: recipient.id, username: recipient.username)
    expect(request.topic.reload.allowed_users).to include(recipient)
  end

  it "sends a message to the approved group after its name changes" do
    group = Fabricate(:group, messageable_level: Group::ALIAS_LEVELS[:everyone])
    tool_class = DiscourseAi::Agents::Tools::CreatePrivateMessage
    params =
      proposal_for(
        tool_class,
        title: "A message for the approved group",
        raw: "This is a message to a group that changed its name.",
        group_names: [group.name],
      )
    group.update!(name: "renamed_pm_group")

    result = run_approved(tool_class, params)

    expect(Topic.find(result.fetch(:topic_id)).allowed_groups).to contain_exactly(group)
  end

  it "returns the same group error for unknown, hidden, and unmessageable recipients" do
    moderator = Fabricate(:moderator)
    source = Fabricate(:private_message_post, user: moderator, recipient: Discourse.system_user)
    hidden =
      Fabricate(
        :group,
        visibility_level: Group.visibility_levels[:owners],
        messageable_level: Group::ALIAS_LEVELS[:everyone],
      )
    unmessageable = Fabricate(:group, messageable_level: Group::ALIAS_LEVELS[:nobody])
    tool =
      DiscourseAi::Agents::Tools::CreatePrivateMessage.new(
        {},
        context: DiscourseAi::Agents::BotContext.new(user: moderator, post: source),
        bot_user: Discourse.system_user,
        llm: nil,
      )

    errors =
      [hidden.name, unmessageable.name, "unknown_pm_group"].map do |name|
        tool.parameters = { group_names: [name] }
        tool.validation_error
      end

    expect(errors).to all(include(error: I18n.t("mcp.errors.group_not_found")))
  end

  it "invites the approved group after its name changes" do
    destination = Fabricate(:private_message_post, user: admin, recipient: recipient).topic
    group = Fabricate(:group, messageable_level: Group::ALIAS_LEVELS[:everyone])
    tool_class = DiscourseAi::Agents::Tools::InviteToPrivateMessage
    params = proposal_for(tool_class, topic_id: destination.id, group_name: group.name)
    group.update!(name: "renamed_invite")

    result = run_approved(tool_class, params)

    expect(result[:group]).to include("id" => group.id, "name" => group.name)
    expect(destination.reload.allowed_groups).to contain_exactly(group)
  end

  it "keeps the approved account as the group ownership target after a rename" do
    group = Fabricate(:group)
    tool_class = DiscourseAi::Agents::Tools::ManageGroupOwners
    params =
      proposal_for(tool_class, group_id: group.id, action: "add", usernames: [recipient.username])
    recipient.update!(username: "renamed_group_owner")

    expect(run_approved(tool_class, params)).to include(usernames: [recipient.username])
    expect(group.group_users.where(owner: true).pluck(:user_id)).to contain_exactly(recipient.id)
  end

  it "keeps the approved account as the group member target after an email changes" do
    group = Fabricate(:group)
    tool_class = DiscourseAi::Agents::Tools::ManageGroupMembers
    params =
      proposal_for(tool_class, group_id: group.id, action: "add", user_emails: [recipient.email])
    recipient.update!(email: "new_group_member@example.com")

    expect(run_approved(tool_class, params)).to include(usernames: [recipient.username])
    expect(group.users).to contain_exactly(recipient)
  end

  it "handles only the approved account's pending membership request after a rename" do
    group = Fabricate(:group)
    group.group_requests.create!(user: recipient)
    tool_class = DiscourseAi::Agents::Tools::HandleGroupMembershipRequest
    params =
      proposal_for(tool_class, group_id: group.id, action: "approve", username: recipient.username)
    recipient.update!(username: "renamed_requester")

    expect(run_approved(tool_class, params)).to include(
      accepted: true,
      username: recipient.username,
    )
    expect(group.users).to contain_exactly(recipient)
    expect(run_approved(tool_class, params)).to include(
      error: I18n.t("mcp.errors.group_membership_request_not_found"),
    )
  end

  it "requires new approval when a pending group request is replaced" do
    group = Fabricate(:group)
    original_request = group.group_requests.create!(user: recipient, reason: "First request")
    tool_class = DiscourseAi::Agents::Tools::HandleGroupMembershipRequest
    params =
      proposal_for(tool_class, group_id: group.id, action: "approve", username: recipient.username)
    original_request.destroy!
    replacement = group.group_requests.create!(user: recipient, reason: "New request")

    expect(run_approved(tool_class, params)).to include(
      error: I18n.t("mcp.errors.group_membership_request_not_found"),
    )
    expect(group.group_requests.reload).to contain_exactly(replacement)
    expect(group.users).to be_empty
  end

  it "does not clear a suspension that was extended after the proposal" do
    recipient.update!(suspended_at: 1.day.ago, suspended_till: 2.days.from_now)
    tool_class = DiscourseAi::Agents::Tools::UnsuspendUser
    params = proposal_for(tool_class, username: recipient.username)
    recipient.update!(suspended_till: 1.week.from_now)

    expect(run_approved(tool_class, params)).to include(
      error: I18n.t("discourse_ai.reviewables.ai_tool_action.restriction_changed"),
    )
    expect(recipient.reload).to be_suspended
  end

  it "checks the requested author both before and after proposing a private reply" do
    destination = Fabricate(:private_message_post, user: admin, recipient: recipient).topic
    tool_class = DiscourseAi::Agents::Tools::ReplyPrivateMessage
    raw = "This reply must be attributed to the requester."
    options = { topic_id: destination.id, raw:, author_username: recipient.username }
    tool =
      tool_class.new(
        options,
        context: DiscourseAi::Agents::BotContext.new(user: admin, post: request),
        bot_user: Discourse.system_user,
        llm: nil,
      )
    expected = I18n.t("mcp.errors.author_must_match", username: admin.username)
    expect(tool.validation_error).to include(error: expected)

    approved = proposal_for(tool_class, **options.except(:author_username))
    expect(
      run_approved(tool_class, approved.merge(author_username: recipient.username)),
    ).to include(error: expected)
    expect(destination.posts.where(raw:)).not_to exist
  end

  it "does not fetch a branch that replaced the approved remote theme branch" do
    remote = Fabricate(:remote_theme, remote_url: "https://example.com/theme.git", branch: "main")
    theme = Fabricate(:theme, remote_theme: remote)
    tool_class = DiscourseAi::Agents::Tools::SyncRemoteTheme
    approved =
      proposal_for(
        tool_class,
        theme_id: theme.id,
        action: "update",
        confirm_external_code: true,
        confirm_run_migrations: true,
      )
    remote.update!(branch: "next")
    RemoteTheme.any_instance.expects(:update_from_remote).never

    expect(run_approved(tool_class, approved)).to include(
      error: I18n.t("discourse_ai.reviewables.ai_tool_action.theme_source_changed"),
    )
  end

  it "requires new approval when a group adds a reader to the destination message" do
    group = Fabricate(:group, messageable_level: Group::ALIAS_LEVELS[:everyone])
    group.add(recipient)
    destination =
      PostCreator.create!(
        admin,
        title: "A group personal message for an approved reply",
        raw: "This is the start of the destination conversation.",
        archetype: Archetype.private_message,
        target_group_names: group.name,
      ).topic
    tool_class = DiscourseAi::Agents::Tools::ReplyPrivateMessage
    raw = "This reply is intended for the approved recipients."
    params = proposal_for(tool_class, topic_id: destination.id, raw:)
    group.remove(recipient)
    group.add(Fabricate(:user))

    expect(run_approved(tool_class, params)).to include(
      error: I18n.t("discourse_ai.ai_bot.forum_write.private_message_audience_changed"),
    )
    expect(destination.posts.where(raw:)).not_to exist
  end

  it "requires new approval when a new destination group changes no current readers" do
    destination = Fabricate(:private_message_post, user: admin, recipient: recipient).topic
    tool_class = DiscourseAi::Agents::Tools::ReplyPrivateMessage
    raw = "This reply is intended for the approved conversation."
    params = proposal_for(tool_class, topic_id: destination.id, raw:)
    group = Fabricate(:group)
    group.add(recipient)
    destination.topic_allowed_groups.create!(group:)

    expect(run_approved(tool_class, params)).to include(
      error: I18n.t("discourse_ai.ai_bot.forum_write.private_message_audience_changed"),
    )
    expect(destination.posts.where(raw:)).not_to exist
  end
end
