# frozen_string_literal: true

RSpec.describe DiscourseAi::Agents::Tools::CloseTopic do
  it "returns the same errors for missing and inaccessible topics" do
    user = Fabricate(:user)
    hidden = Fabricate(:topic, category: Fabricate(:private_category, group: Fabricate(:group)))
    context = DiscourseAi::Agents::BotContext.new(user:)

    [hidden.id, Topic.maximum(:id) + 1].each do |topic_id|
      tool =
        described_class.new(
          { topic_id:, closed: true, reason: "" },
          context:,
          bot_user: Discourse.system_user,
          llm: nil,
        )
      expect(tool.invoke).to include(
        error: I18n.t("discourse_ai.ai_bot.close_topic.errors.no_reason"),
      )

      tool.parameters = { topic_id:, closed: true, reason: "Close the topic" }
      expect(tool.invoke).to include(
        error: I18n.t("discourse_ai.ai_bot.close_topic.errors.not_found"),
      )
    end
  end
end
