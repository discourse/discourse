# frozen_string_literal: true

RSpec.describe DiscourseAi::Agents::Tools::UpdateTopic do
  it "checks title and tag argument shape before proposing an update" do
    admin = Fabricate(:admin)
    topic = Fabricate(:post, user: admin).topic
    context = DiscourseAi::Agents::BotContext.new(user: admin, topic:)
    tool = described_class.new({}, context:, bot_user: Discourse.system_user, llm: nil)
    errors =
      [{ title: "" }, { tags: [""] }].map do |attributes|
        tool.parameters = { topic_id: topic.id, **attributes }
        tool.validation_error
      end

    expect(errors).to all(
      include(error: I18n.t("discourse_ai.ai_bot.forum_write.invalid_topic_metadata")),
    )
  end

  it "compares public original tags and preserves hidden tags on public conversations" do
    SiteSetting.tagging_enabled = true
    admin = Fabricate(:admin)
    topic = Fabricate(:post, user: admin).topic
    public_tag = Fabricate(:tag)
    hidden_tag = Fabricate(:tag)
    create_hidden_tags([hidden_tag.name])
    topic.tags = [public_tag, hidden_tag]
    context = DiscourseAi::Agents::BotContext.new(user: admin, topic:)
    tool =
      described_class.new(
        { topic_id: topic.id, title: "A revised topic title", original_tags: [public_tag.name] },
        context:,
        bot_user: Discourse.system_user,
        llm: nil,
      )

    result = tool.invoke
    expect(result).to include(success: true)
    expect(result.fetch(:topic).fetch(:tags)).to eq([public_tag.name])

    tool.parameters = { topic_id: topic.id, tags: [] }
    expect(tool.invoke).to eq(status: "error", error: I18n.t("invalid_access"))
    expect(topic.reload.tags).to contain_exactly(public_tag, hidden_tag)
  end
end
