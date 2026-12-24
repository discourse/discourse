# frozen_string_literal: true

RSpec.describe Admin::UsersController do
  fab!(:admin)

  before do
    enable_current_plugin
    sign_in(admin)
  end

  describe "#index" do
    context "with AI bot sources" do
      fab!(:moderator)
      fab!(:bot) do
        Fabricate(:user, id: -101, username: "source_bot", email: "source_bot@example.com")
      end
      fab!(:other_bot) { Fabricate(:user, id: -102) }
      fab!(:unattributed_bot) { Fabricate(:user, id: -103) }
      fab!(:agent) { Fabricate(:ai_agent, user: bot) }

      def listed_user(user)
        response.parsed_body.find { |entry| entry["id"] == user.id }
      end

      it "links all associated agents and models, including disabled agents" do
        disabled_agent = Fabricate(:ai_agent, user: bot, enabled: false)
        model = Fabricate(:llm_model)
        model.update_column(:user_id, bot.id)

        get "/admin/users/list/bots.json"

        expect(response.status).to eq(200)
        expect(listed_user(bot)["sources"]).to eq(
          [
            {
              "label" => agent.name,
              "url" => "/admin/plugins/discourse-ai/ai-agents/#{agent.id}/edit",
            },
            {
              "label" => disabled_agent.name,
              "url" => "/admin/plugins/discourse-ai/ai-agents/#{disabled_agent.id}/edit",
            },
            {
              "label" => model.display_name,
              "url" => "/admin/plugins/discourse-ai/ai-llms/#{model.id}/edit",
            },
          ],
        )
        expect(listed_user(unattributed_bot)["sources"]).to eq([])
      end

      it "retains historical attribution without a configuration link or duplicate source" do
        [bot, other_bot].each do |user|
          Fabricate(
            :user_custom_field,
            user:,
            name: DiscourseAi::AiBot::HISTORICAL_AI_USER_CUSTOM_FIELD,
            value: "true",
          )
        end

        get "/admin/users/list/bots.json"

        expect(listed_user(other_bot)["sources"]).to eq(
          [{ "label" => I18n.t("discourse_ai.ai_bot.sources.historical") }],
        )
        expect(listed_user(bot)["sources"].size).to eq(1)
        expect(listed_user(bot)["sources"].first["url"]).to end_with("/#{agent.id}/edit")
      end

      it "omits configuration metadata for moderators" do
        sign_in(moderator)

        get "/admin/users/list/bots.json"

        expect(response.status).to eq(200)
        expect(listed_user(bot)).not_to have_key("sources")
      end

      it "omits configuration metadata for moderators while the plugin is disabled" do
        SiteSetting.discourse_ai_enabled = false
        sign_in(moderator)

        get "/admin/users/list/bots.json"

        expect(response.status).to eq(200)
        expect(listed_user(bot)).not_to have_key("sources")
        expect(listed_user(bot)).not_to have_key("bot_inactive")
      end

      it "keeps sources unlinked and noted when the plugin is disabled" do
        SiteSetting.discourse_ai_enabled = false

        get "/admin/users/list/bots.json"

        expect(response.status).to eq(200)
        expect(listed_user(bot)["sources"]).to eq(
          [
            {
              "label" => agent.name,
              "note" => I18n.t("discourse_ai.ai_bot.sources.plugin_disabled"),
            },
          ],
        )
      end

      it "marks AI bots inactive only while the plugin is disabled" do
        get "/admin/users/list/bots.json"
        expect(listed_user(bot)).not_to have_key("bot_inactive")

        SiteSetting.discourse_ai_enabled = false
        get "/admin/users/list/bots.json"

        expect(listed_user(bot)["bot_inactive"]).to eq(true)
        expect(listed_user(unattributed_bot)["bot_inactive"]).to eq(false)
      end

      it "links the spam detection bot to its settings" do
        SiteSetting.ai_spam_detection_user_id = other_bot.id

        get "/admin/users/list/bots.json"

        expect(response.status).to eq(200)
        expect(listed_user(other_bot)["sources"]).to eq(
          [
            {
              "label" => I18n.t("discourse_ai.ai_bot.sources.spam_detection"),
              "url" => "/admin/plugins/discourse-ai/ai-spam",
            },
          ],
        )
      end

      it "does not enrich other users lists" do
        get "/admin/users/list/new.json"

        expect(response.status).to eq(200)
        expect(listed_user(bot)).not_to have_key("sources")
      end

      it "respects subfolder installations" do
        set_subfolder "/forum"

        get "/admin/users/list/bots.json"

        expect(listed_user(bot)["sources"].first["url"]).to eq(
          "/forum/admin/plugins/discourse-ai/ai-agents/#{agent.id}/edit",
        )
      end

      it "loads source associations once for only the returned page" do
        Fabricate(:ai_agent, user: other_bot)

        queries =
          track_sql_queries { get "/admin/users/list/bots.json", params: { filter: bot.username } }
        source_queries =
          queries.select { |sql| sql.match?(/FROM "(?:ai_agents|llm_models|user_custom_fields)"/) }

        expect(listed_user(bot)["sources"].size).to eq(1)
        expect(response.parsed_body.map { |entry| entry["id"] }).to eq([bot.id])
        expect(source_queries.grep(/FROM "ai_agents"/).size).to eq(1)
        expect(source_queries.grep(/FROM "llm_models"/).size).to eq(1)
        expect(source_queries.grep(/FROM "user_custom_fields"/).size).to eq(1)

        queries = track_sql_queries { get "/admin/users/list/bots.json" }
        expect(listed_user(other_bot)["sources"].size).to eq(1)
        expect(queries.grep(/FROM "ai_agents"/).size).to eq(1)
        expect(queries.grep(/FROM "llm_models"/).size).to eq(1)
        expect(queries.grep(/FROM "user_custom_fields"/).size).to eq(1)
      end
    end
  end

  describe "#show" do
    context "with AI bot sources" do
      fab!(:moderator)
      fab!(:bot) do
        Fabricate(:user, id: -101, username: "source_bot", email: "source_bot@example.com")
      end
      fab!(:other_bot) { Fabricate(:user, id: -102) }
      fab!(:unattributed_bot) { Fabricate(:user, id: -103) }
      fab!(:agent) { Fabricate(:ai_agent, user: bot) }

      it "links an external agent directly from the bot's admin user page" do
        external_bot = Fabricate(:bot, interactive_bot: true)
        external_agent = Fabricate(:ai_agent, external_bot: true, user: external_bot)

        get "/admin/users/#{external_bot.id}.json"

        expect(response).to have_http_status(:ok)
        expect(response.parsed_body["sources"]).to eq(
          [
            {
              "label" => external_agent.name,
              "url" => "/admin/plugins/discourse-ai/ai-agents/#{external_agent.id}/external",
            },
          ],
        )
      end

      it "keeps the detailed bot source attribution private to admins" do
        sign_in(moderator)

        get "/admin/users/#{bot.id}.json"

        expect(response).to have_http_status(:ok)
        expect(response.parsed_body).not_to have_key("sources")
      end
    end
  end

  describe "#delete_posts_batch" do
    fab!(:target_user, :user)
    fab!(:other_user, :user)

    before { Topic.any_instance.stubs(:topic_chat_channel).returns(nil) }

    it "keeps audit logs since the batch only soft-deletes posts" do
      first_post = Fabricate(:post, user: admin)
      target_post = Fabricate(:post, topic: first_post.topic, user: target_user)
      other_post = Fabricate(:post, topic: first_post.topic, user: other_user)
      target_log = Fabricate(:ai_api_audit_log, post_id: target_post.id)
      other_log = Fabricate(:ai_api_audit_log, post_id: other_post.id)

      put "/admin/users/#{target_user.id}/delete_posts_batch.json"

      expect(response.status).to eq(200)
      expect(response.parsed_body["posts_deleted"]).to eq(1)
      expect(target_post.reload.deleted_at).to be_present
      expect(AiApiAuditLog.where(id: target_log.id)).to be_exists
      expect(AiApiAuditLog.where(id: other_log.id)).to be_exists
    end
  end

  describe "#destroy" do
    fab!(:target_user, :user)
    fab!(:other_user, :user)

    before { Topic.any_instance.stubs(:topic_chat_channel).returns(nil) }

    it "deletes the target user's identity and content audit logs" do
      target_post = Fabricate(:post, user: target_user)
      topic = target_post.topic
      target_user_log = Fabricate(:ai_api_audit_log, user_id: target_user.id)
      target_post_log = Fabricate(:ai_api_audit_log, post_id: target_post.id)
      target_topic_log = Fabricate(:ai_api_audit_log, topic_id: topic.id)
      other_post = Fabricate(:post, user: other_user)
      other_topic = other_post.topic
      other_user_log = Fabricate(:ai_api_audit_log, user_id: other_user.id)
      other_post_log = Fabricate(:ai_api_audit_log, post_id: other_post.id)
      other_topic_log = Fabricate(:ai_api_audit_log, topic_id: other_topic.id)

      delete "/admin/users/#{target_user.id}.json", params: { delete_posts: true }

      expect(response.status).to eq(200)
      expect(
        AiApiAuditLog.where(id: [target_user_log.id, target_post_log.id, target_topic_log.id]),
      ).to be_empty
      expect(
        AiApiAuditLog.where(id: [other_user_log.id, other_post_log.id, other_topic_log.id]).pluck(
          :id,
        ),
      ).to contain_exactly(other_user_log.id, other_post_log.id, other_topic_log.id)
    end

    it "purges content logs through the delete-all-posts then delete-user flow" do
      target_post = Fabricate(:post, user: target_user)
      topic = target_post.topic
      target_user_log = Fabricate(:ai_api_audit_log, user_id: target_user.id)
      target_post_log = Fabricate(:ai_api_audit_log, post_id: target_post.id)
      target_topic_log = Fabricate(:ai_api_audit_log, topic_id: topic.id)

      put "/admin/users/#{target_user.id}/delete_posts_batch.json"

      # posts are only soft-deleted here, so the logs must survive until the
      # account itself is removed
      expect(target_post.reload.deleted_at).to be_present
      expect(
        AiApiAuditLog.where(id: [target_user_log.id, target_post_log.id, target_topic_log.id]),
      ).to be_exists

      delete "/admin/users/#{target_user.id}.json", params: { delete_posts: true }

      expect(response.status).to eq(200)
      expect(
        AiApiAuditLog.where(id: [target_user_log.id, target_post_log.id, target_topic_log.id]),
      ).to be_empty
    end

    it "leaves audit logs when deleting a user with posts is forbidden" do
      target_post = Fabricate(:post, user: target_user)
      topic = target_post.topic
      target_user_log = Fabricate(:ai_api_audit_log, user_id: target_user.id)
      target_post_log = Fabricate(:ai_api_audit_log, post_id: target_post.id)
      target_topic_log = Fabricate(:ai_api_audit_log, topic_id: topic.id)

      delete "/admin/users/#{target_user.id}.json"

      expect(response.status).to eq(403)
      expect(
        AiApiAuditLog.where(
          id: [target_user_log.id, target_post_log.id, target_topic_log.id],
        ).pluck(:id),
      ).to contain_exactly(target_user_log.id, target_post_log.id, target_topic_log.id)
    end
  end
end
