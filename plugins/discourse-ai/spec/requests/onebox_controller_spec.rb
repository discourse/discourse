# frozen_string_literal: true

RSpec.describe OneboxController do
  before do
    prepare_ai_bot_fixtures(bots: [claude_2])
    SiteSetting.ai_bot_allowed_groups = "10"
    SiteSetting.ai_bot_public_sharing_allowed_groups = "10"
  end

  fab!(:claude_2) { Fabricate(:llm_model, name: "claude-2") }
  fab!(:agent) { Fabricate(:ai_agent, default_llm: claude_2).tap(&:ensure_user!) }
  fab!(:user) { Fabricate(:user, refresh_auto_groups: true) }
  fab!(:attacker) { Fabricate(:user, refresh_auto_groups: true) }
  fab!(:bot_user) { agent.user }

  fab!(:user_pm_share) do
    pm_topic = Fabricate(:private_message_topic, user: user, recipient: bot_user)
    # a different unknown user
    Fabricate(:post, topic: pm_topic, user: user)
    Fabricate(
      :post,
      topic: pm_topic,
      user: bot_user,
      custom_fields: {
        DiscourseAi::AiBot::POST_AI_AGENT_ID_FIELD => agent.id,
        DiscourseAi::AiBot::POST_AI_LLM_MODEL_ID_FIELD => claude_2.id,
        DiscourseAi::AiBot::POST_AI_LLM_NAME_FIELD => "Claude-2",
      },
    )
    Fabricate(:post, topic: pm_topic, user: user)
    pm_topic
  end

  describe "#show" do
    context "with a shared AI conversation" do
      it "does not expose a trashed conversation through a local onebox preview" do
        source_post = user_pm_share.posts.last
        source_post.update!(raw: "private transcript excerpt")
        conversation = SharedAiConversation.share_conversation(user, user_pm_share)
        user_pm_share.trash!

        sign_in(attacker)
        get "/onebox.json", params: { url: conversation.url }

        expect(response).to have_http_status(:success)
        expect(response.body).not_to include(source_post.raw)
      end
    end
  end
end
