# frozen_string_literal: true

describe DiscourseAi::Agents::Tools do
  fab!(:user) { Fabricate(:user, trust_level: TrustLevel[2], refresh_auto_groups: true) }
  fab!(:recipient) { Fabricate(:user, trust_level: TrustLevel[2], refresh_auto_groups: true) }
  fab!(:invitee) { Fabricate(:user, trust_level: TrustLevel[2], refresh_auto_groups: true) }
  fab!(:admin)

  before { enable_current_plugin }

  def invoke(tool_class, params, context: private_conversation_context(user))
    tool_class.new(params, bot_user: Discourse.system_user, llm: nil, context:).invoke
  end

  it "creates, replies to, and invites participants to personal messages without wiping saved drafts" do
    create_tool = DiscourseAi::Agents::Tools::CreatePrivateMessage
    reply_tool = DiscourseAi::Agents::Tools::ReplyPrivateMessage
    invite_tool = DiscourseAi::Agents::Tools::InviteToPrivateMessage
    ctx = private_conversation_context(user)

    [create_tool, reply_tool, invite_tool].each do |tool_class|
      expect(tool_class.signature.dig(:json_schema, "properties")).not_to have_key(
        "author_username",
      )
    end
    expect(
      invoke(
        create_tool,
        {
          title: "Spoof check",
          raw: "Hello there friend",
          usernames: [recipient.username],
          author_username: user.username,
        },
        context: ctx,
      ),
    ).to include(status: "error", error: include("author_username"))

    created =
      invoke(
        create_tool,
        { title: "Project update", raw: "Initial PM body text", usernames: [recipient.username] },
        context: ctx,
      )
    expect(created).to include(title: "Project update", post_number: 1)
    pm = Topic.find(created[:topic_id])
    expect(pm.user_id).to eq(user.id)

    draft_key = "topic_#{pm.id}"
    Draft.set(user, draft_key, 0, { reply: "My unsent PM draft" }.to_json)

    replied = invoke(reply_tool, { topic_id: pm.id, raw: "Follow-up PM reply text" }, context: ctx)
    expect(replied).to include(topic_id: pm.id, post_number: 2)
    expect(Post.find(replied[:id]).user_id).to eq(user.id)
    expect(Draft.find_by(user:, draft_key:)&.parsed_data&.dig("reply")).to eq("My unsent PM draft")

    invited = invoke(invite_tool, { topic_id: pm.id, username: invitee.username }, context: ctx)
    expect(invited).to include(topic_id: pm.id, recipient_type: "user", status: "added")
    expect(pm.reload.allowed_users).to include(invitee)

    # duplicate user invite returns a tool error instead of raising
    expect(
      invoke(invite_tool, { topic_id: pm.id, username: invitee.username }, context: ctx),
    ).to include(status: "error")

    # duplicate group invite rescues ActiveRecord::RecordInvalid
    group = Fabricate(:group, messageable_level: Group::ALIAS_LEVELS[:everyone])
    expect(
      invoke(invite_tool, { topic_id: pm.id, group_name: group.name }, context: ctx),
    ).to include(recipient_type: "group", status: "added")
    expect(
      invoke(invite_tool, { topic_id: pm.id, group_name: group.name }, context: ctx),
    ).to include(status: "error")

    # email invite for an existing user returns submitted without adding them
    existing_email_user = Fabricate(:user)
    SiteSetting.invite_allowed_groups = Group::AUTO_GROUPS[:trust_level_0].to_s
    expect(
      invoke(
        invite_tool,
        { topic_id: pm.id, email_address: existing_email_user.email },
        context: ctx,
      ),
    ).to include(
      recipient_type: "email",
      status: "submitted",
      participant_added: false,
      outcome_confirmed: false,
    )
    expect(pm.reload.allowed_users).not_to include(existing_email_user)
  end

  it "refuses targeting the active AI conversation, shared topics, suspended users, or non-member PMs" do
    public_context =
      DiscourseAi::Agents::BotContext.new(user:, topic: Fabricate(:topic, user:), messages: [])
    expect(
      invoke(
        DiscourseAi::Agents::Tools::CreatePrivateMessage,
        { title: "Blocked", raw: "Body text here", usernames: [recipient.username] },
        context: public_context,
      ),
    ).to eq(
      status: "error",
      error: I18n.t("discourse_ai.ai_bot.mcp_tool.private_conversation_required"),
    )

    suspended_user = Fabricate(:user, suspended_till: 1.day.from_now)
    suspended_ctx = private_conversation_context(suspended_user)
    expect(
      DiscourseAi::Agents::Tools::CreatePrivateMessage.available_for_context?(suspended_ctx),
    ).to eq(false)
    expect(
      invoke(
        DiscourseAi::Agents::Tools::CreatePrivateMessage,
        { title: "Blocked", raw: "Body text here", usernames: [recipient.username] },
        context: suspended_ctx,
      ),
    ).to eq(
      status: "error",
      error: I18n.t("discourse_ai.ai_bot.personal_writes.errors.not_allowed"),
    )

    ctx = private_conversation_context(user)
    expect(
      invoke(
        DiscourseAi::Agents::Tools::ReplyPrivateMessage,
        { topic_id: ctx.topic_id, raw: "Injected turn" },
        context: ctx,
      ),
    ).to eq(
      status: "error",
      error: I18n.t("discourse_ai.ai_bot.personal_writes.errors.not_allowed"),
    )
    expect(
      invoke(
        DiscourseAi::Agents::Tools::InviteToPrivateMessage,
        { topic_id: ctx.topic_id, username: invitee.username },
        context: ctx,
      ),
    ).to eq(
      status: "error",
      error: I18n.t("discourse_ai.ai_bot.personal_writes.errors.not_allowed"),
    )

    other_pm = Fabricate(:private_message_topic, user: recipient)
    admin_ctx = private_conversation_context(admin)
    expect(
      invoke(
        DiscourseAi::Agents::Tools::ReplyPrivateMessage,
        { topic_id: other_pm.id, raw: "Admin intrusion" },
        context: admin_ctx,
      ),
    ).to eq(status: "error", error: I18n.t("mcp.errors.private_message_not_found"))
    expect(
      invoke(
        DiscourseAi::Agents::Tools::InviteToPrivateMessage,
        { topic_id: other_pm.id, username: invitee.username },
        context: admin_ctx,
      ),
    ).to eq(status: "error", error: I18n.t("mcp.errors.private_message_not_found"))
  end

  it "suppresses bot reply loops when replying to a bot PM" do
    SiteSetting.ai_bot_enabled = true
    SiteSetting.ai_bot_allowed_groups = Group::AUTO_GROUPS[:trust_level_0].to_s
    Group.refresh_automatic_groups!(:trust_level_0)
    llm_model = Fabricate(:fake_model)
    SiteSetting.ai_default_llm_model = "custom:#{llm_model.id}"
    agent =
      AiAgent.create!(
        name: "PmLoopTestAgent",
        description: "Test",
        system_prompt: "Test",
        default_llm_id: llm_model.id,
        allowed_group_ids: [Group::AUTO_GROUPS[:trust_level_0]],
        allow_personal_messages: true,
      )
    agent.ensure_user!
    bot_pm =
      Fabricate(
        :private_message_topic,
        user:,
        topic_allowed_users: [
          Fabricate.build(:topic_allowed_user, user:),
          Fabricate.build(:topic_allowed_user, user: agent.user),
        ],
      )
    Fabricate(:post, topic: bot_pm, user:)

    expect do
      PostCreator.create!(user, topic_id: bot_pm.id, raw: "Normal PM reply to bot")
    end.to change { Jobs::CreateAiReply.jobs.size }.by(1)

    expect do
      result =
        invoke(
          DiscourseAi::Agents::Tools::ReplyPrivateMessage,
          { topic_id: bot_pm.id, raw: "Agent-sent reply to bot PM" },
          context: private_conversation_context(user),
        )
      expect(Post.find(result[:id]).user_id).to eq(user.id)
    end.not_to change { Jobs::CreateAiReply.jobs.size }
  end
end
