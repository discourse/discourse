# frozen_string_literal: true

require_relative "../../../support/tool_replies"

describe DiscourseAi::Agents::Tools do
  include_context "with scripted tool replies"

  fab!(:user) { Fabricate(:user, trust_level: TrustLevel[2], refresh_auto_groups: true) }
  fab!(:admin)
  fab!(:category)

  before { enable_current_plugin }

  def build_tool(tool_class, params, actor: user, bot_user: Discourse.system_user)
    context = DiscourseAi::Agents::BotContext.new(user: actor, messages: [])
    tool_class.new(params, bot_user:, llm: nil, context:)
  end

  it "creates a public topic and reply as the requester while blocking PM replies and author spoofing" do
    create_topic = DiscourseAi::Agents::Tools::CreateTopic
    create_post = DiscourseAi::Agents::Tools::CreatePost

    expect(create_topic.signature.dig(:json_schema, "properties")).not_to have_key(
      "author_username",
    )
    expect(create_post.signature.dig(:json_schema, "properties")).not_to have_key("author_username")
    expect(
      build_tool(
        create_topic,
        { title: "Spoofed", raw: "Body text here", author_username: user.username },
      ).invoke,
    ).to include(status: "error", error: include("author_username"))

    created =
      build_tool(
        create_topic,
        { title: "New discussion topic", raw: "Opening body text here", category_id: category.id },
      ).invoke
    expect(created).to include(
      queued: false,
      title: "New discussion topic",
      username: user.username,
    )
    topic = Topic.find(created[:topic_id])
    expect(topic.user_id).to eq(user.id)

    hidden_category = Fabricate(:private_category, group: Group[:staff])
    expect(
      build_tool(
        create_topic,
        { title: "Hidden probe", raw: "Body text here", category_id: hidden_category.id },
      ).invoke,
    ).to include(status: "error")

    replied =
      build_tool(create_post, { topic_id: topic.id, raw: "Follow-up reply from requester" }).invoke
    expect(replied).to include(queued: false, topic_id: topic.id, post_number: 2)
    expect(Post.find(replied[:id]).user_id).to eq(user.id)

    pm = Fabricate(:private_message_topic, user:)
    expect(build_tool(create_post, { topic_id: pm.id, raw: "PM reply" }).invoke).to eq(
      status: "error",
      error: I18n.t("mcp.errors.topic_not_found"),
    )
  end

  it "updates a public topic and deletes or recovers the requester's own post while refusing PMs" do
    topic = Fabricate(:topic, user:, category:)
    Fabricate(:post, topic:, user:)
    reply = Fabricate(:post, topic:, user:, post_number: 2, raw: "My removable reply")

    updated =
      build_tool(
        DiscourseAi::Agents::Tools::UpdateTopic,
        { topic_id: topic.id, title: "Renamed public topic" },
      ).invoke
    expect(updated).to include(success: true, topic_id: topic.id, updated_fields: ["title"])
    expect(topic.reload.title).to eq("Renamed public topic")

    deleted =
      build_tool(
        DiscourseAi::Agents::Tools::SetPostDeleted,
        { post_id: reply.id, deleted: true },
      ).invoke
    expect(deleted).to eq(post_id: reply.id, deleted: true)
    expect(reply.reload.user_deleted).to eq(true)

    recovered =
      build_tool(
        DiscourseAi::Agents::Tools::SetPostDeleted,
        { post_id: reply.id, deleted: false },
      ).invoke
    expect(recovered).to eq(post_id: reply.id, deleted: false)
    expect(reply.reload.user_deleted).to eq(false)

    begin
      RateLimiter.enable
      SiteSetting.max_post_deletions_per_minute = 1
      expect(
        build_tool(
          DiscourseAi::Agents::Tools::SetPostDeleted,
          { post_id: reply.id, deleted: true },
        ).invoke,
      ).to eq(post_id: reply.id, deleted: true)
      limited =
        build_tool(
          DiscourseAi::Agents::Tools::SetPostDeleted,
          { post_id: reply.id, deleted: false },
        ).invoke
      expect(limited[:status]).to eq("error")
      expect(limited[:error]).not_to eq(
        I18n.t("discourse_ai.ai_bot.topic_writes.errors.not_allowed"),
      )
      expect(reply.reload.user_deleted).to eq(true)
    ensure
      RateLimiter.disable
    end

    pm = Fabricate(:private_message_topic, user:)
    pm_post = Fabricate(:post, topic: pm, user:, raw: "Secret PM post")
    expect(
      build_tool(DiscourseAi::Agents::Tools::UpdateTopic, { topic_id: pm.id, title: "New" }).invoke,
    ).to eq(status: "error", error: I18n.t("mcp.errors.topic_not_found"))
    expect(
      build_tool(
        DiscourseAi::Agents::Tools::SetPostDeleted,
        { post_id: pm_post.id, deleted: true },
      ).invoke,
    ).to eq(status: "error", error: I18n.t("mcp.errors.post_not_found"))
  end

  it "pins and unpins a public topic with approval preview and refuses PMs or unauthorized users" do
    topic = Fabricate(:topic, category:)
    pin_tool =
      build_tool(
        DiscourseAi::Agents::Tools::SetTopicPin,
        { topic_id: topic.id, mode: "category" },
        actor: admin,
      )
    expect(DiscourseAi::Agents::Tools::SetTopicPin.requires_approval?).to eq(true)
    expect(pin_tool.approval_changes).to eq(
      [{ label: "Changing status:", before: "Unpinned", after: "Pinned" }],
    )
    expect(pin_tool.invoke).to include(topic_id: topic.id, pinned: true, pinned_globally: false)
    expect(topic.reload.pinned_at).to be_present

    unpin_result =
      build_tool(
        DiscourseAi::Agents::Tools::SetTopicPin,
        { topic_id: topic.id, mode: "unpin" },
        actor: admin,
      ).invoke
    expect(unpin_result).to include(topic_id: topic.id, pinned: false, pinned_globally: false)

    expect(
      build_tool(
        DiscourseAi::Agents::Tools::SetTopicPin,
        { topic_id: topic.id, mode: "global" },
        actor: user,
      ).invoke,
    ).to eq(status: "error", error: I18n.t("discourse_ai.ai_bot.topic_writes.errors.not_allowed"))

    pm = Fabricate(:private_message_topic, user: admin)
    pm_pin =
      build_tool(
        DiscourseAi::Agents::Tools::SetTopicPin,
        { topic_id: pm.id, mode: "category" },
        actor: admin,
      )
    expect(pm_pin.validation_error).to eq(
      status: "error",
      error: I18n.t("mcp.errors.topic_not_found"),
    )
    expect(pm_pin.invoke).to eq(status: "error", error: I18n.t("mcp.errors.topic_not_found"))
  end

  it "refuses requester-attributed topic writes when there is no human requester" do
    bot_context = DiscourseAi::Agents::BotContext.new(user: Discourse.system_user, messages: [])
    result =
      DiscourseAi::Agents::Tools::CreateTopic.new(
        { title: "Bot topic", raw: "Body text here" },
        bot_user: Discourse.system_user,
        llm: nil,
        context: bot_context,
      ).invoke
    expect(result).to eq(
      status: "error",
      error: I18n.t("discourse_ai.ai_bot.topic_writes.errors.not_allowed"),
    )
  end

  it "queues approval when require_approval is enabled on the agent for UpdateTopic and SetPostDeleted" do
    llm_model = Fabricate(:fake_model)
    agent =
      AiAgent.create!(
        name: "ApprovalTopicWritesAgent",
        description: "Test",
        system_prompt: "Test",
        tools: %w[UpdateTopic SetPostDeleted],
        require_approval: true,
        default_llm_id: llm_model.id,
        allowed_group_ids: [Group::AUTO_GROUPS[:staff]],
      )
    agent.ensure_user!
    bot = DiscourseAi::Agents::Bot.as(agent.user, agent: agent.class_instance.new, model: llm_model)

    other_topic = Fabricate(:topic, user:, category:)
    Fabricate(:post, topic: other_topic, user:)
    destination = Fabricate(:category)
    ctx = DiscourseAi::Agents::BotContext.new(user: admin, messages: [])

    update_tool =
      DiscourseAi::Agents::Tools::UpdateTopic.new(
        { topic_id: other_topic.id, category_id: destination.id },
        bot_user: agent.user,
        llm: nil,
        context: ctx,
      )
    update_result = reply_with_tool(bot, update_tool, ctx)
    expect(update_result[:status]).to eq("pending_approval")
    expect(other_topic.reload.category_id).to eq(category.id)
    expect(ReviewableAiToolAction.last.perform(admin, :approve)).to be_success
    expect(other_topic.reload.category_id).to eq(destination.id)

    admin_topic = Fabricate(:topic, user: admin, category:)
    opening_post = Fabricate(:post, topic: admin_topic, user: admin)
    Fabricate(:post, topic: admin_topic, user:, post_number: 2)
    delete_tool =
      DiscourseAi::Agents::Tools::SetPostDeleted.new(
        { post_id: opening_post.id, deleted: true },
        bot_user: agent.user,
        llm: nil,
        context: ctx,
      )
    delete_result = reply_with_tool(bot, delete_tool, ctx)
    expect(delete_result[:status]).to eq("pending_approval")
    expect(admin_topic.reload.deleted_at).to be_nil
    expect(ReviewableAiToolAction.last.perform(admin, :approve)).to be_success
    expect(admin_topic.reload.deleted_at).to be_present
  end
end
