# frozen_string_literal: true

RSpec.describe Jobs::TitleExternalBotConversation do
  fab!(:user)
  fab!(:bot_user) { Fabricate(:bot, interactive_bot: true) }
  fab!(:llm_model)
  fab!(:agent) do
    Fabricate(:ai_agent, external_bot: true, user: bot_user, title_llm_model: llm_model)
  end
  fab!(:topic) do
    Fabricate(
      :private_message_topic,
      user:,
      recipient: bot_user,
      title: I18n.t("discourse_ai.ai_bot.default_pm_prefix"),
    )
  end
  fab!(:first_post) { Fabricate(:post, topic:, user:) }

  before do
    enable_current_plugin
    SiteSetting.ai_bot_enabled = true
    topic.custom_fields[DiscourseAi::AiBot::TOPIC_AI_BOT_PM_FIELD] = "t"
    topic.custom_fields[DiscourseAi::AiBot::TOPIC_AI_AGENT_ID_FIELD] = agent.id
    topic.save_custom_fields
  end

  it "names the conversation after the external bot's first reply" do
    reply = nil
    expect_enqueued_with(
      job: :title_external_bot_conversation,
      args: {
        expected_title: topic.title,
      },
    ) { reply = PostCreator.create!(bot_user, topic_id: topic.id, raw: "Here are the details.") }

    DiscourseAi::Completions::Llm.with_prepared_responses(["Shipping details"]) do
      described_class.new.execute(post_id: reply.id, expected_title: topic.title)
    end

    expect(topic.reload.title).to eq("Shipping details")
  end

  it "ignores human-titled PMs and PMs outside AI conversations" do
    normal_pm =
      Fabricate(:private_message_topic, user:, recipient: bot_user, title: topic.title).tap do |pm|
        Fabricate(:post, topic: pm, user:)
        pm.upsert_custom_fields(DiscourseAi::AiBot::TOPIC_AI_AGENT_ID_FIELD => agent.id)
      end
    topic.update!(title: "A title chosen by the sender")

    expect_not_enqueued_with(job: :title_external_bot_conversation) do
      [topic, normal_pm].each do |pm|
        PostCreator.create!(bot_user, topic_id: pm.id, raw: "Here are the details for #{pm.id}.")
      end
    end
  end
end
