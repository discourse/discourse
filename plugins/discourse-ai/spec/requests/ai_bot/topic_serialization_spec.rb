# frozen_string_literal: true

RSpec.describe "AI Bot Topic Serialization" do
  fab!(:current_user, :user)
  fab!(:bot_user) { Fabricate(:user, id: ::BotUser.new(DiscourseAi::PLUGIN_NAME).next_id) }

  include_context "with AI bot enabled"

  before { sign_in(current_user) }

  it "identifies external bot PMs for participants outside the agent's allowed groups" do
    bot = Fabricate(:bot, interactive_bot: true)
    agent =
      Fabricate(
        :ai_agent,
        external_bot: true,
        user: bot,
        allowed_group_ids: [Group::AUTO_GROUPS[:staff]],
      )
    pm_topic = Fabricate(:private_message_topic, user: bot, recipient: current_user)
    Fabricate(:post, topic: pm_topic, user: bot)
    pm_topic.update!(
      custom_fields: {
        DiscourseAi::AiBot::TOPIC_AI_BOT_PM_FIELD => true,
        DiscourseAi::AiBot::TOPIC_AI_AGENT_ID_FIELD => agent.id,
      },
    )

    get "/t/#{pm_topic.id}.json"

    expect(response.status).to eq(200)
    expect(response.parsed_body).to include("is_external_bot_pm" => true)
  end

  describe "llm_name in post serializer" do
    it "includes llm_name when custom field is set in a PM" do
      pm_topic = Fabricate(:private_message_topic, user: current_user)

      # Create a bot post with the custom field set
      bot_post =
        Fabricate(
          :post,
          topic: pm_topic,
          user: bot_user,
          custom_fields: {
            DiscourseAi::AiBot::POST_AI_LLM_NAME_FIELD => "bob",
          },
        )

      get "/t/#{pm_topic.id}.json"
      expect(response.status).to eq(200)

      json = response.parsed_body
      bot_post_data = json["post_stream"]["posts"].find { |p| p["id"] == bot_post.id }

      expect(bot_post_data).to have_key("llm_name")
      expect(bot_post_data["llm_name"]).to eq("bob")
    end
  end
end
