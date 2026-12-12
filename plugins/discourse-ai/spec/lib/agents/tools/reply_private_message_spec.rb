# frozen_string_literal: true

RSpec.describe DiscourseAi::Agents::Tools::ReplyPrivateMessage do
  it "refuses to propose a reply when system message replies are disabled" do
    SiteSetting.enable_system_message_replies = false
    requester = Fabricate(:moderator)
    source = Fabricate(:private_message_post, user: requester, recipient: Discourse.system_user)
    destination =
      Fabricate(:private_message_topic, user: Discourse.system_user, subtype: "system_message")
    destination.allowed_users << requester
    tool =
      described_class.new(
        { topic_id: destination.id, raw: "A reply to the system message." },
        context: DiscourseAi::Agents::BotContext.new(user: requester, post: source),
        bot_user: Discourse.system_user,
        llm: nil,
      )

    expect(tool.validation_error).to include(
      error: I18n.t("discourse_ai.ai_bot.forum_write.private_message_not_allowed"),
    )
  end
end
