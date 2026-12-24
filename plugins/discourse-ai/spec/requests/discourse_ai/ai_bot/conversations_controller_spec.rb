# frozen_string_literal: true

RSpec.describe DiscourseAi::AiBot::ConversationsController do
  fab!(:current_user, :user)
  fab!(:other_user, :user)
  fab!(:bot_user, :user)
  fab!(:conversation) do
    Fabricate(:private_message_topic, user: current_user, recipient: bot_user, title: "AI PM")
  end
  fab!(:starred_conversation) do
    Fabricate(
      :private_message_topic,
      user: current_user,
      recipient: bot_user,
      title: "Starred AI PM",
    )
  end
  fab!(:other_conversation) do
    Fabricate(:private_message_topic, user: other_user, recipient: bot_user, title: "Other AI PM")
  end
  fab!(:normal_pm) { Fabricate(:private_message_topic, user: current_user, recipient: other_user) }
  fab!(:regular_topic, :topic)

  before do
    enable_current_plugin
    [conversation, starred_conversation, other_conversation].each { |topic| mark_ai_bot_pm(topic) }
  end

  describe "#create" do
    it "delivers the personal message to an external agent without an LLM" do
      Group.refresh_automatic_groups_for_user!(current_user)
      bot = Fabricate(:bot, interactive_bot: true, last_seen_at: nil)
      agent =
        Fabricate(
          :ai_agent,
          external_bot: true,
          user: bot,
          allowed_group_ids: [Group::AUTO_GROUPS[:trust_level_0]],
        )
      SiteSetting.ai_bot_enabled = true
      SiteSetting.ai_bot_allowed_groups = Group::AUTO_GROUPS[:trust_level_0]
      SiteSetting.ai_default_llm_model = ""
      sign_in(current_user)

      expect_not_enqueued_with(job: :create_ai_reply) do
        post "/discourse-ai/ai-bot/conversations.json",
             params: {
               raw: "Hello, can you help me find my order?",
               target_username: bot.username,
               ai_agent_id: agent.id,
             }
      end

      expect(response.status).to eq(200), response.body
      topic = Topic.find(response.parsed_body["topic_id"])
      expect(topic.topic_allowed_users.pluck(:user_id)).to contain_exactly(current_user.id, bot.id)
      expect(topic.custom_fields[DiscourseAi::AiBot::TOPIC_AI_AGENT_ID_FIELD].to_i).to eq(agent.id)
      expect(topic.custom_fields[DiscourseAi::AiBot::TOPIC_AI_LLM_MODEL_ID_FIELD]).to be_nil

      alerts =
        MessageBus.track_publish("/notification-alert/#{bot.id}") do
          Jobs::PostAlert.new.execute(post_id: topic.first_post.id, new_record: true)
        end
      expect(alerts.sole.data).to include(topic_id: topic.id)

      current_user_json =
        CurrentUserSerializer.new(current_user, scope: current_user.guardian).as_json[:current_user]
      expect(current_user_json[:ai_enabled_chat_bots]).to include(
        a_hash_including(
          "agent_id" => agent.id,
          "external_bot" => true,
          "has_default_llm" => false,
        ),
      )
      expect(DiscourseAi::Configuration::AgentEnumerator.values.pluck(:value)).not_to include(
        agent.id,
      )

      agent.update!(enabled: false)
      normal_message =
        PostCreator.create!(
          current_user,
          title: "A normal personal message",
          raw: "This should stay in the personal messages inbox.",
          archetype: Archetype.private_message,
          target_usernames: bot.username,
        )
      expect(
        normal_message.topic.custom_fields[DiscourseAi::AiBot::TOPIC_AI_BOT_PM_FIELD],
      ).to be_nil
    end
  end

  describe "#index" do
    describe "GET /" do
      fab!(:bot_allowed_group, :group)
      fab!(:llm_model)
      fab!(:conversation_agent) do
        Fabricate(
          :ai_agent,
          allowed_group_ids: [bot_allowed_group.id],
          allow_personal_messages: true,
          default_llm: llm_model,
        ).tap(&:ensure_user!)
      end

      before do
        toggle_enabled_bots(bots: [llm_model])
        SiteSetting.ai_bot_enabled = true
        SiteSetting.ai_bot_allowed_groups = bot_allowed_group.id.to_s
        SiteSetting.top_menu = "latest|new|top|categories"
        SiteSetting.default_homepage = "ai-conversations"
        SiteSetting.has_login_hint = false
      end

      it "renders conversations as the homepage for people who can use the bot" do
        bot_allowed_group.add(current_user)
        sign_in(current_user)

        get "/"

        expect(response.status).to eq(200)
        expect(response.body).to include(
          '<meta name="discourse_current_homepage" content="ai-conversations">',
        )
      end

      it "renders the top menu homepage for people outside the bot's allowed groups" do
        sign_in(current_user)

        get "/"

        expect(response.status).to eq(200)
        expect(response.body).to include(
          '<meta name="discourse_current_homepage" content="latest">',
        )
      end

      it "renders the conversations preview for anonymous visitors when they're allowed a preview" do
        SiteSetting.ai_bot_allowed_groups =
          "#{bot_allowed_group.id}|#{Group::AUTO_GROUPS[:anonymous_users]}"

        get "/"

        expect(response.status).to eq(200)
        expect(response.body).to include(
          '<meta name="discourse_current_homepage" content="ai-conversations">',
        )
      end

      it "renders the top menu homepage for anonymous visitors without a preview" do
        get "/"

        expect(response.status).to eq(200)
        expect(response.body).to include(
          '<meta name="discourse_current_homepage" content="latest">',
        )
      end

      it "renders the topic list for crawlers even when anonymous visitors get a preview" do
        SiteSetting.ai_bot_allowed_groups =
          "#{bot_allowed_group.id}|#{Group::AUTO_GROUPS[:anonymous_users]}"

        get "/", headers: { "HTTP_USER_AGENT" => "Googlebot" }

        expect(response.status).to eq(200)
        expect(response.body).to include(regular_topic.title)
      end
    end

    describe "GET /discourse-ai/ai-bot/conversations" do
      it "renders the app for anonymous visitors, so they can preview it or log in" do
        get "/discourse-ai/ai-bot/conversations"

        expect(response.status).to eq(200)
      end

      it "requires login for the conversation list" do
        get "/discourse-ai/ai-bot/conversations.json"

        expect(response.status).to eq(403)
      end
    end

    describe "GET /discourse-ai/ai-bot/conversations.json" do
      before do
        sign_in(current_user)
        DiscourseAi::AiBot::ConversationStar.create!(
          user: current_user,
          topic: starred_conversation,
        )
        DiscourseAi::AiBot::ConversationStar.create!(user: other_user, topic: other_conversation)
      end

      it "returns starred conversations first" do
        get "/discourse-ai/ai-bot/conversations.json"

        expect(response.status).to eq(200)
        json = response.parsed_body

        expect(json).not_to have_key("starred_conversations")
        expect(json["conversations"].first["id"]).to eq(starred_conversation.id)
        expect(json["conversations"].first["ai_conversation_starred"]).to eq(true)
        expect(json["conversations"].map { |topic| topic["id"] }).to include(conversation.id)
        expect(json["conversations"].map { |topic| topic["id"] }).not_to include(normal_pm.id)
        expect(json["conversations"].map { |topic| topic["id"] }).not_to include(
          other_conversation.id,
        )
      end

      it "lists conversations an external agent starts for every human invited directly" do
        ai_users = Fabricate(:group, users: [current_user, other_user])
        SiteSetting.ai_bot_allowed_groups = ai_users.id.to_s
        bot = Fabricate(:bot, interactive_bot: true)
        agent =
          Fabricate(:ai_agent, external_bot: true, user: bot, allowed_group_ids: [ai_users.id])
        start_conversation = ->(*users) do
          PostCreator.create!(
            bot,
            title: "Your order has shipped",
            raw: "Your order is on its way, reply here with any questions.",
            archetype: Archetype.private_message,
            target_usernames: users.map(&:username).join(","),
          ).topic
        end

        bot_started = start_conversation.call(current_user, other_user)
        expect(bot_started.custom_fields[DiscourseAi::AiBot::TOPIC_AI_AGENT_ID_FIELD].to_i).to eq(
          agent.id,
        )
        outsider_pm = start_conversation.call(current_user, Fabricate(:user))
        expect(outsider_pm.custom_fields[DiscourseAi::AiBot::TOPIC_AI_BOT_PM_FIELD]).to be_nil

        [current_user, other_user].each do |user|
          sign_in(user)
          get "/discourse-ai/ai-bot/conversations.json"
          expect(response.parsed_body["conversations"].pluck("id")).to include(bot_started.id)

          put "/discourse-ai/ai-bot/conversations/#{bot_started.id}/starred.json",
              params: {
                starred: true,
              }
          expect(response.status).to eq(200)
        end
      end

      it "caps starred conversations returned on the first page" do
        extra_starred_conversations =
          2.times.map do |index|
            topic =
              Fabricate(
                :private_message_topic,
                user: current_user,
                recipient: bot_user,
                title: "Extra starred AI PM #{index}",
              )
            mark_ai_bot_pm(topic)
            DiscourseAi::AiBot::ConversationStar.create!(user: current_user, topic: topic)
            topic
          end

        stub_const(DiscourseAi::AiBot::ConversationStar, :MAX_STARS_PER_USER, 2) do
          get "/discourse-ai/ai-bot/conversations.json"
        end

        expect(response.status).to eq(200)
        starred_records =
          response.parsed_body["conversations"].select { |topic| topic["ai_conversation_starred"] }
        expect(starred_records.length).to eq(2)
        expect(starred_records.map { |topic| topic["id"] }).to all(
          be_in([starred_conversation.id, *extra_starred_conversations.map(&:id)]),
        )
      end
    end
  end

  describe "#update_starred" do
    before { sign_in(current_user) }

    it "stars a conversation for the current user" do
      put "/discourse-ai/ai-bot/conversations/#{conversation.id}/starred.json",
          params: {
            starred: true,
          }

      expect(response.status).to eq(200)
      expect(response.parsed_body["starred"]).to eq(true)
      expect(
        DiscourseAi::AiBot::ConversationStar.exists?(user: current_user, topic: conversation),
      ).to eq(true)
    end

    it "does not honor a supplied user_id" do
      put "/discourse-ai/ai-bot/conversations/#{conversation.id}/starred.json",
          params: {
            starred: true,
            user_id: other_user.id,
          }

      expect(response.status).to eq(200)
      expect(
        DiscourseAi::AiBot::ConversationStar.exists?(user: current_user, topic: conversation),
      ).to eq(true)
      expect(
        DiscourseAi::AiBot::ConversationStar.exists?(user: other_user, topic: conversation),
      ).to eq(false)
    end

    it "is idempotent when starring" do
      DiscourseAi::AiBot::ConversationStar.create!(user: current_user, topic: conversation)

      expect do
        put "/discourse-ai/ai-bot/conversations/#{conversation.id}/starred.json",
            params: {
              starred: true,
            }
      end.not_to change { DiscourseAi::AiBot::ConversationStar.count }

      expect(response.status).to eq(200)
    end

    it "unstars a conversation for only the current user" do
      DiscourseAi::AiBot::ConversationStar.create!(user: current_user, topic: conversation)
      DiscourseAi::AiBot::ConversationStar.create!(user: other_user, topic: conversation)

      put "/discourse-ai/ai-bot/conversations/#{conversation.id}/starred.json",
          params: {
            starred: false,
          }

      expect(response.status).to eq(200)
      expect(response.parsed_body["starred"]).to eq(false)
      expect(
        DiscourseAi::AiBot::ConversationStar.exists?(user: current_user, topic: conversation),
      ).to eq(false)
      expect(
        DiscourseAi::AiBot::ConversationStar.exists?(user: other_user, topic: conversation),
      ).to eq(true)
    end

    it "is idempotent when unstarring" do
      expect do
        put "/discourse-ai/ai-bot/conversations/#{conversation.id}/starred.json",
            params: {
              starred: false,
            }
      end.not_to change { DiscourseAi::AiBot::ConversationStar.count }

      expect(response.status).to eq(200)
    end

    it "rejects a missing starred param" do
      put "/discourse-ai/ai-bot/conversations/#{conversation.id}/starred.json"

      expect(response.status).to eq(400)
    end

    it "returns 404 for a non-existent topic" do
      put "/discourse-ai/ai-bot/conversations/99999999/starred.json", params: { starred: true }

      expect(response.status).to eq(404)
    end

    it "returns 404 and does not star another user's AI bot PM" do
      put "/discourse-ai/ai-bot/conversations/#{other_conversation.id}/starred.json",
          params: {
            starred: true,
          }

      expect(response.status).to eq(404)
      expect(
        DiscourseAi::AiBot::ConversationStar.exists?(user: current_user, topic: other_conversation),
      ).to eq(false)
    end

    it "returns 404 and does not star a non-AI PM" do
      put "/discourse-ai/ai-bot/conversations/#{normal_pm.id}/starred.json",
          params: {
            starred: true,
          }

      expect(response.status).to eq(404)
      expect(
        DiscourseAi::AiBot::ConversationStar.exists?(user: current_user, topic: normal_pm),
      ).to eq(false)
    end

    it "returns 404 and does not star a regular topic" do
      put "/discourse-ai/ai-bot/conversations/#{regular_topic.id}/starred.json",
          params: {
            starred: true,
          }

      expect(response.status).to eq(404)
      expect(
        DiscourseAi::AiBot::ConversationStar.exists?(user: current_user, topic: regular_topic),
      ).to eq(false)
    end
  end

  def mark_ai_bot_pm(topic)
    topic.custom_fields[DiscourseAi::AiBot::TOPIC_AI_BOT_PM_FIELD] = "t"
    topic.save!
  end
end
