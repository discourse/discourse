# frozen_string_literal: true

RSpec.describe DiscourseAi::Agents::Tools::ForumWriteTool do
  fab!(:user)
  fab!(:topic)

  it "refuses to propose topic changes the requester cannot make" do
    context = DiscourseAi::Agents::BotContext.new(user:, topic:)
    {
      DiscourseAi::Agents::Tools::SetTopicPin => {
        mode: "category",
      },
      DiscourseAi::Agents::Tools::UpdateTopic => {
        title: "A different topic title",
      },
    }.each do |tool_class, parameters|
      tool =
        tool_class.new(
          parameters.merge(topic_id: topic.id),
          context:,
          bot_user: Discourse.system_user,
          llm: nil,
        )
      expect(tool.validation_error).to include(error: I18n.t("invalid_access"))
    end
  end

  it "returns the same reply-parent error for a missing post and a hidden whisper" do
    SiteSetting.whispers_allowed_groups = Group::AUTO_GROUPS[:admins]
    whisper = Fabricate(:post, topic:, post_type: Post.types[:whisper])
    context = DiscourseAi::Agents::BotContext.new(user:, topic:)
    errors =
      [whisper.post_number, whisper.post_number + 1].map do |post_number|
        DiscourseAi::Agents::Tools::CreatePost.new(
          {
            topic_id: topic.id,
            reply_to_post_number: post_number,
            raw: "This reply needs a visible parent.",
          },
          context:,
          bot_user: Discourse.system_user,
          llm: nil,
        ).validation_error
      end

    expect(errors).to all(include(error: I18n.t("mcp.errors.post_not_found")))
  end

  it "does not offer to delete an already deleted post" do
    deleted = Fabricate(:post, topic:, user:, deleted_at: Time.current)
    tool =
      DiscourseAi::Agents::Tools::SetPostDeleted.new(
        { post_id: deleted.id, deleted: true },
        context: DiscourseAi::Agents::BotContext.new(user:, topic:),
        bot_user: Discourse.system_user,
        llm: nil,
      )

    expect(tool.validation_error).to include(error: I18n.t("mcp.errors.post_not_found"))
  end

  it "requires a Boolean before proposing a post deletion or restore" do
    post = Fabricate(:post, topic:, user:)
    tool =
      DiscourseAi::Agents::Tools::SetPostDeleted.new(
        { post_id: post.id, deleted: "false" },
        context: DiscourseAi::Agents::BotContext.new(user:, topic:),
        bot_user: Discourse.system_user,
        llm: nil,
      )

    expect(tool.validation_error).to include(
      error: I18n.t("discourse_ai.ai_bot.forum_write.invalid_post_deleted"),
    )
  end

  it "leaves replies to personal messages to the dedicated tool" do
    admin = Fabricate(:admin)
    source = Fabricate(:private_message_post, user: admin, recipient: Discourse.system_user)
    destination = Fabricate(:private_message_post, user: admin, recipient: user).topic
    raw = "A reply to the destination personal message."
    tool =
      DiscourseAi::Agents::Tools::CreatePost.new(
        { topic_id: destination.id, raw: },
        context: DiscourseAi::Agents::BotContext.new(user: admin, post: source),
        bot_user: Discourse.system_user,
        llm: nil,
      )

    expect(tool.validation_error).to include(error: I18n.t("mcp.errors.topic_not_found"))
    expect(tool.invoke).to include(error: I18n.t("mcp.errors.topic_not_found"))
    expect(destination.posts.where(raw:)).not_to exist
  end

  it "checks the current topic type again when the reply is written" do
    tool =
      DiscourseAi::Agents::Tools::CreatePost.new(
        { topic_id: topic.id, raw: "A proposed reply for a public topic." },
        context: DiscourseAi::Agents::BotContext.new(user:, topic:),
        bot_user: Discourse.system_user,
        llm: nil,
      )
    current_topic = topic.dup
    current_topic.archetype = Archetype.private_message
    NewPostManager.expects(:create_reply!).yields(current_topic, nil)

    expect(tool.invoke).to include(error: I18n.t("mcp.errors.topic_not_found"))
  end

  it "does not restore an author's post stub after the author loses access to its topic" do
    post = Fabricate(:post, topic:, user:, user_deleted: true)
    topic.update!(category: Fabricate(:private_category, group: Fabricate(:group)))
    tool =
      DiscourseAi::Agents::Tools::SetPostDeleted.new(
        { post_id: post.id, deleted: false },
        context: DiscourseAi::Agents::BotContext.new(user:, post:),
        bot_user: Discourse.system_user,
        llm: nil,
      )

    expect(tool.invoke).to include(error: I18n.t("invalid_access"))
    expect(post.reload).to be_user_deleted
  end

  it "checks tags added during topic creation against the public conversation audience" do
    SiteSetting.tagging_enabled = true
    admin = Fabricate(:admin)
    tag = Fabricate(:tag)
    create_hidden_tags([tag.name])
    Fabricate(
      :watched_word,
      word: "butterfly",
      action: WatchedWord.actions[:tag],
      replacement: tag.name,
    )
    title = "A discussion about butterfly wings"
    tool =
      DiscourseAi::Agents::Tools::CreateTopic.new(
        { title:, raw: "A public topic about the colors of a butterfly." },
        context: DiscourseAi::Agents::BotContext.new(user: admin, topic:),
        bot_user: Discourse.system_user,
        llm: nil,
      )

    expect(tool.validation_error).to be_nil
    expect(tool.invoke).to include(error: I18n.t("invalid_access"))
    expect(Topic.where(title:)).not_to exist
  end

  it "refuses a restricted tag when creating a topic from a public conversation" do
    SiteSetting.tagging_enabled = true
    admin = Fabricate(:admin)
    tag = Fabricate(:tag)
    create_hidden_tags([tag.name])
    raw = "A proposal for a topic with a restricted tag."
    tool =
      DiscourseAi::Agents::Tools::CreateTopic.new(
        { title: "A topic with a restricted tag", raw:, tags: [tag.name] },
        context: DiscourseAi::Agents::BotContext.new(user: admin, topic:),
        bot_user: Discourse.system_user,
        llm: nil,
      )

    expect(tool.validation_error).to include(error: I18n.t("invalid_access"))
    expect(tool.invoke).to include(error: I18n.t("invalid_access"))
    expect(Post.where(raw:)).not_to exist
  end
end
