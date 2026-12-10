# frozen_string_literal: true

describe "AI agent user card" do
  fab!(:admin)
  fab!(:agent) { Fabricate(:ai_agent).tap(&:ensure_user!) }

  before do
    enable_current_plugin
    SiteSetting.ai_bot_enabled = true
  end

  it "opens the agent editor from the avatar on the user card" do
    bot = agent.user
    topic = Fabricate(:private_message_topic, user: admin, recipient: bot)
    Fabricate(:post, topic:, user: admin)
    reply =
      Fabricate(
        :post,
        topic:,
        user: bot,
        custom_fields: {
          DiscourseAi::AiBot::POST_AI_AGENT_ID_FIELD => agent.id,
        },
      )
    topic_page = PageObjects::Pages::Topic.new
    user_card = PageObjects::Components::UserCard.new

    sign_in(admin)
    topic_page.visit_topic(topic)
    topic_page.click_post_author_avatar(reply)

    expect(user_card).to be_showing_user(bot.username)
    user_card.click_avatar

    expect(page).to have_current_path("/admin/plugins/discourse-ai/ai-agents/#{agent.id}/edit")
    expect(PageObjects::Pages::AdminAiAgent.new).to have_agent_user(bot.username)
  end
end
