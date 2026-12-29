# frozen_string_literal: true

require "rotp"

RSpec.describe DiscourseAi::Admin::AiAgentsController do
  fab!(:admin)
  fab!(:admin_2, :admin)
  fab!(:ai_agent)
  fab!(:embedding_definition)
  fab!(:llm_model)

  before do
    enable_current_plugin
    sign_in(admin)
    SiteSetting.ai_embeddings_selected_model = embedding_definition.id
    SiteSetting.ai_embeddings_enabled = true
  end

  describe "external bots" do
    it "tracks copied instructions for each external connection across admins" do
      bot = Fabricate(:bot, interactive_bot: true)
      agent = Fabricate(:ai_agent, user: bot, external_bot: true)
      path = "/admin/plugins/discourse-ai/ai-agents"

      put "#{path}/#{agent.id}/instructions-copied.json"
      expect(response).to have_http_status(:no_content)
      sign_in(admin_2)
      get "#{path}/#{agent.id}/external.json"
      expect(response.parsed_body.dig("ai_agent", "setup", "instructions_copied")).to eq(true)

      delete "#{path}/#{agent.id}.json"
      expect(response).to have_http_status(:no_content)
      connect_external_bot(create_bot: false, user_id: bot.id, generate_api_key: false)
      expect(response.parsed_body.dig("ai_agent", "setup", "instructions_copied")).to eq(false)

      put "#{path}/#{ai_agent.id}/instructions-copied.json"
      expect(response).to have_http_status(:not_found)
    end

    # parity: plugin-ai.agents.external
    it "connects an existing interactive bot, lists candidates, and keeps engine and user immutable" do
      bot = Fabricate(:bot, interactive_bot: true)
      replacement = Fabricate(:bot, interactive_bot: true)
      Fabricate(:bot)
      Fabricate(:bot, interactive_bot: true, active: false)
      llm_model.update_columns(user_id: Fabricate(:bot, interactive_bot: true).id)
      key = Fabricate(:api_key, user: bot, last_used_at: 2.minutes.ago)
      Fabricate(:post, user: bot, created_at: 1.day.ago)

      post "/admin/plugins/discourse-ai/ai-agents.json",
           params: {
             ai_agent: {
               name: "Support bot",
               description: "Answers support questions",
               external_bot: true,
               user_id: bot.id,
               tools: ["Search"],
               title_llm_model_id: llm_model.id,
             },
           },
           as: :json

      expect(response.status).to eq(201)
      created = response.parsed_body["ai_agent"]
      expect(created).to include(
        "external_bot" => true,
        "user_id" => bot.id,
        "title_llm_model_id" => llm_model.id,
      )
      expect(created).not_to have_key("system_prompt")
      expect(created.dig("user", "username")).to eq(bot.username)
      expect(created["setup"]).to include(
        "api_keys" => {
          "active" => 1,
          "global" => 0,
          "last_used_at" => key.last_used_at.as_json,
        },
        "generated_keys" => 0,
        "last_posted_at" => nil,
      )
      expect(response.parsed_body).not_to have_key("generated_api_key")

      get "/admin/plugins/discourse-ai/ai-agents/bot-candidates.json"
      expect(response.status).to eq(200)
      expect(response.parsed_body["bot_candidates"]).to contain_exactly(
        a_hash_including("id" => bot.id, "has_api_key" => true, "agent_name" => "Support bot"),
        a_hash_including("id" => replacement.id, "has_api_key" => false, "agent_name" => nil),
      )
      expect(response.parsed_body["ai_bot_feature"]).to include(
        "enabled" => false,
        "can_enable" => true,
        "ai_agents" => a_kind_of(Integer),
        "bot_accounts_to_create" => a_kind_of(Integer),
        "models" => a_kind_of(Array),
        "allowed_groups" => a_kind_of(Array),
        "sidebar_link" => SiteSetting.ai_bot_add_to_community_section,
        "header_button" => SiteSetting.ai_bot_add_to_header,
      )

      put "/admin/plugins/discourse-ai/ai-agents/#{created["id"]}.json",
          params: {
            ai_agent: {
              external_bot: false,
              user_id: replacement.id,
              name: "Updated support",
              system_prompt: "Ignored",
              allow_topic_mentions: false,
            },
          },
          as: :json

      expect(response.status).to eq(200)
      expect(AiAgent.find(created["id"])).to have_attributes(
        external_bot: true,
        user_id: bot.id,
        name: "Updated support",
        system_prompt: "",
        allow_topic_mentions: true,
      )
    end

    it "excludes managed admin bots from onboarding and refuses to connect them or issue a key" do
      bot = Fabricate(:bot, interactive_bot: true, admin: true)
      bot.bot_role_grants.create!(role: :admin, timeframe: "forever", granted_by: admin)

      get "/admin/plugins/discourse-ai/ai-agents/bot-candidates.json"
      expect(response.parsed_body["bot_candidates"].pluck("id")).not_to include(bot.id)

      expect do
        connect_external_bot(create_bot: false, user_id: bot.id, generate_api_key: true)
      end.not_to change(ApiKey, :count)
      expect(response).to have_http_status(:unprocessable_entity)
      expect(AiAgent.exists?(user_id: bot.id)).to eq(false)
    end

    it "reports unavailable bots in setup and refuses to generate a key if the bot becomes staff" do
      connect_external_bot(generate_api_key: false)
      agent = AiAgent.find(response.parsed_body.dig("ai_agent", "id"))
      agent.user.update!(active: false)

      get "/admin/plugins/discourse-ai/ai-agents/#{agent.id}/external.json"
      expect(response).to have_http_status(:ok)
      expect(response.parsed_body.dig("ai_agent", "setup")).to include(
        "bot_available" => false,
        "trust_level" => 2,
      )

      agent.user.update!(active: true, moderator: true)

      expect do
        post "/admin/plugins/discourse-ai/ai-agents/#{agent.id}/api-key.json"
      end.not_to change(ApiKey, :count)
      expect(response).to have_http_status(:forbidden)
    end

    it "keeps an existing connection available and can generate a key after a managed grant" do
      connect_external_bot(generate_api_key: false)
      agent = AiAgent.find(response.parsed_body.dig("ai_agent", "id"))
      bot = agent.user
      bot.grant_admin!
      bot.bot_role_grants.create!(role: :admin, timeframe: "forever", granted_by: admin)

      get "/admin/plugins/discourse-ai/ai-agents/#{agent.id}/external.json"

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body.dig("ai_agent", "setup", "bot_available")).to eq(true)

      post "/admin/plugins/discourse-ai/ai-agents/#{agent.id}/api-key.json"

      expect(response).to have_http_status(:created)
      expect(bot.api_keys.sole).to be_global
    end

    # parity: plugin-ai.agents.generate-api-key.intent-mismatch
    it "refuses a 2FA-confirmed key when the agent's bot changed after the challenge" do
      factor = Fabricate(:user_second_factor_totp, user: admin)
      bot, other = Array.new(2) { Fabricate(:bot, interactive_bot: true) }
      agent = Fabricate(:ai_agent, external_bot: true, user: bot)
      [bot, other].each do |b|
        b.grant_admin!
        b.bot_role_grants.create!(role: :admin, timeframe: "forever", granted_by: admin)
      end
      path = "/admin/plugins/discourse-ai/ai-agents/#{agent.id}/api-key.json"

      post path, xhr: true
      expect(response).to have_http_status(:forbidden)
      nonce = response.parsed_body.fetch("second_factor_challenge_nonce")
      post "/session/2fa.json",
           params: {
             nonce:,
             second_factor_method: UserSecondFactor.methods[:totp],
             second_factor_token: ROTP::TOTP.new(factor.data).now,
           }
      expect(response).to have_http_status(:ok)
      agent.update_columns(user_id: other.id)

      expect do post path, params: { second_factor_nonce: nonce }, xhr: true end.not_to change(
        ApiKey,
        :count,
      )
      expect(response).to have_http_status(:forbidden)
    end

    it "provisions a trusted interactive bot and saves the agent configuration without an API key" do
      group = Fabricate(:group)
      post "/admin/plugins/discourse-ai/ai-agents.json",
           params: {
             ai_agent: {
               name: "Support bot",
               description: "Answers support questions",
               external_bot: true,
               create_bot: true,
               allowed_group_ids: [group.id],
             },
           },
           as: :json

      expect(response.status).to eq(201)
      agent = AiAgent.find(response.parsed_body.dig("ai_agent", "id"))
      expect(agent).to have_attributes(
        name: "Support bot",
        description: "Answers support questions",
        allowed_group_ids: [group.id],
      )
      expect(agent.user).to be_interactive_bot.and(be_active)
      expect(agent.user.trust_level).to eq(TrustLevel[2])
      expect(ApiKey.where(user: agent.user)).to be_empty
    end

    it "creates a new bot, a single-user global key, and staff logs" do
      expect do connect_external_bot(bot_username: "support_bot", bot_trust_level: 1) end.to change(
        User,
        :count,
      ).by(1).and(change(ApiKey, :count).by(1))

      expect(response).to have_http_status(:created)
      agent = AiAgent.find(response.parsed_body.dig("ai_agent", "id"))
      key = ApiKey.with_key(response.parsed_body.fetch("generated_api_key")).sole
      expect(agent.user).to have_attributes(
        username: "support_bot",
        trust_level: 1,
        interactive_bot: true,
      )
      expect(key).to have_attributes(
        user_id: agent.user_id,
        scope_mode: "global",
        created_by_id: admin.id,
      )
      expect(key.description).to include(agent.name)
      expect(response.parsed_body.dig("ai_agent", "setup", "generated_keys")).to eq(1)
      expect(UserHistory.where(acting_user_id: admin.id)).to include(
        have_attributes(action: UserHistory.actions[:create_bot], target_user_id: agent.user_id),
        have_attributes(action: UserHistory.actions[:api_key_create], subject: key.truncated_key),
      )
    end

    it "rolls back the new bot and staff log when the agent is invalid" do
      expect do connect_external_bot(name: ai_agent.name) end.to not_change(AiAgent, :count)
        .and(not_change(User, :count))
        .and(not_change(ApiKey, :count))
        .and(not_change(UserHistory, :count))

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body["errors"]).to include("Name has already been taken")
    end

    it "rejects usernames that fail core validation without leaving records" do
      expect do connect_external_bot(bot_username: "invalid!username") end.to not_change(
        AiAgent,
        :count,
      )
        .and(not_change(User, :count))
        .and(not_change(ApiKey, :count))
        .and(not_change(UserHistory, :count))

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body["errors"].join).to include("Username")
    end

    it "accepts trust level 4 but rejects levels outside 1–4 and non-integers" do
      [0, 5, 2.5, "2.5", nil].each do |trust_level|
        expect { connect_external_bot(bot_trust_level: trust_level) }.not_to change(User, :count)
        expect(response).to have_http_status(:bad_request)
      end

      connect_external_bot(bot_trust_level: 4)
      expect(response).to have_http_status(:created)
      expect(response.parsed_body.dig("ai_agent", "setup", "trust_level")).to eq(4)
    end

    it "shares the core bot creation rate limit" do
      RateLimiter.enable
      9.times do |index|
        post "/admin/users/bots.json", params: { bot: { username: "core_bot_#{index}" } }, as: :json
        expect(response).to have_http_status(:created)
      end
      connect_external_bot
      expect(response).to have_http_status(:created)

      expect { connect_external_bot(bot_username: "rate_limited_bot") }.not_to change(User, :count)
      expect(response).to have_http_status(:too_many_requests)
    end

    it "creates a key for an existing bot without changing its trust level" do
      bot = Fabricate(:bot, interactive_bot: true, trust_level: 3)
      connect_external_bot(create_bot: false, user_id: bot.id, bot_trust_level: 1)

      expect(response).to have_http_status(:created)
      key = ApiKey.with_key(response.parsed_body.fetch("generated_api_key")).sole
      expect(key).to have_attributes(user_id: bot.id, scope_mode: "global", created_by_id: admin.id)
      expect(bot.reload.trust_level).to eq(3)
      expect(UserHistory.where(acting_user_id: admin.id)).to include(
        have_attributes(action: UserHistory.actions[:api_key_create], subject: key.truncated_key),
      )
    end

    it "generates a key on demand and does not return it on subsequent reads" do
      agent = Fabricate(:ai_agent, external_bot: true, user: Fabricate(:bot, interactive_bot: true))
      post "/admin/plugins/discourse-ai/ai-agents/#{agent.id}/api-key.json"

      expect(response).to have_http_status(:created)
      raw_key = response.parsed_body.fetch("generated_api_key")
      key = ApiKey.with_key(raw_key).sole
      expect(key).to have_attributes(
        user_id: agent.user_id,
        scope_mode: "global",
        created_by_id: admin.id,
      )
      expect(response.parsed_body.dig("ai_agent", "setup", "generated_keys")).to eq(1)
      expect(UserHistory.where(acting_user_id: admin.id)).to include(
        have_attributes(action: UserHistory.actions[:api_key_create], subject: key.truncated_key),
      )

      get "/admin/plugins/discourse-ai/ai-agents/#{agent.id}/external.json"
      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).not_to have_key("generated_api_key")
      expect(response.body).not_to include(raw_key)
      expect(response.parsed_body["ai_bot_feature"]).to include(
        "enabled" => false,
        "can_enable" => true,
        "sidebar_link" => SiteSetting.ai_bot_add_to_community_section,
      )
    end

    it "does not generate keys for LLM agents" do
      expect do
        post "/admin/plugins/discourse-ai/ai-agents/#{ai_agent.id}/api-key.json"
      end.not_to change(ApiKey, :count)
      expect(response).to have_http_status(:forbidden)
    end

    it "resolves the subfolder agent editor only for the bot's own connection" do
      set_subfolder "/forum"
      bot = Fabricate(:bot, interactive_bot: true)
      agent = Fabricate(:ai_agent, external_bot: true, user: bot)
      other = Fabricate(:bot, interactive_bot: true)

      [
        [bot, "/forum/admin/plugins/discourse-ai/ai-agents/#{agent.id}/external"],
        [other, "/forum/admin/users/#{other.id}/#{other.username}"],
      ].each do |target, path|
        put "/admin/users/#{target.id}/bot_roles/admin.json",
            params: {
              timeframe: "week",
              return_to: "ai_external_agent",
              return_id: agent.id,
            }
        expect(response).to have_http_status(:ok)
        token = Jobs::BotAdminConfirmationEmail.jobs.last.fetch("args").first.fetch("token")
        post "/u/confirm-bot-admin/#{token}.json"
        expect(response.parsed_body.fetch("redirect_url")).to eq(path)
      end
    end

    it "cancels only the disconnected agent's pending admin request by default" do
      bot = Fabricate(:bot, interactive_bot: true)
      agent = Fabricate(:ai_agent, external_bot: true, user: bot)
      put "/admin/users/#{bot.id}/bot_roles/admin.json",
          params: {
            timeframe: "week",
            return_to: "ai_external_agent",
            return_id: agent.id,
          }
      token = Jobs::BotAdminConfirmationEmail.jobs.last.fetch("args").first.fetch("token")
      get "/admin/plugins/discourse-ai/ai-agents/#{agent.id}/external.json"
      expect(response.parsed_body.dig("ai_agent", "setup", "pending_admin_confirmation")).to eq(
        true,
      )

      delete "/admin/plugins/discourse-ai/ai-agents/#{agent.id}.json"
      expect(response).to have_http_status(:no_content)
      post "/u/confirm-bot-admin/#{token}.json"
      expect(response).to have_http_status(:gone)
      expect(bot.reload).not_to be_admin

      agent = Fabricate(:ai_agent, external_bot: true, user: bot)
      put "/admin/users/#{bot.id}/bot_roles/admin.json", params: { timeframe: "week" }
      token = Jobs::BotAdminConfirmationEmail.jobs.last.fetch("args").first.fetch("token")
      delete "/admin/plugins/discourse-ai/ai-agents/#{agent.id}.json"
      expect(response).to have_http_status(:no_content)
      post "/u/confirm-bot-admin/#{token}.json"
      expect(response).to have_http_status(:ok)
      expect(bot.reload).to be_admin
    end

    it "hides pending email confirmation when the requester is no longer eligible" do
      bot = Fabricate(:bot, interactive_bot: true)
      agent = Fabricate(:ai_agent, external_bot: true, user: bot)
      put "/admin/users/#{bot.id}/bot_roles/admin.json",
          params: {
            timeframe: "week",
            return_to: "ai_external_agent",
            return_id: agent.id,
          }
      admin.update!(admin: false)
      sign_in(admin_2)

      get "/admin/plugins/discourse-ai/ai-agents/#{agent.id}/external.json"

      setup = response.parsed_body.dig("ai_agent", "setup")
      expect(setup.dig("bot_roles", "admin", "pending")).to be_nil
      expect(setup).to include("pending_admin_confirmation" => false)
    end

    it "hides a pending change when its expected grant has been replaced" do
      bot = Fabricate(:bot, interactive_bot: true)
      agent = Fabricate(:ai_agent, external_bot: true, user: bot)
      bot.grant_admin!
      previous = bot.bot_role_grants.create!(role: :admin, timeframe: "forever", granted_by: admin)
      put "/admin/users/#{bot.id}/bot_roles/admin.json",
          params: {
            timeframe: "week",
            return_to: "ai_external_agent",
            return_id: agent.id,
          }
      previous.destroy!
      bot.bot_role_grants.create!(role: :admin, timeframe: "forever", granted_by: admin)

      get "/admin/plugins/discourse-ai/ai-agents/#{agent.id}/external.json"

      setup = response.parsed_body.dig("ai_agent", "setup")
      expect(setup.dig("bot_roles", "admin")).to include("state" => "managed", "pending" => nil)
      expect(setup).to include("pending_admin_confirmation" => false)
    end

    it "returns a surviving email confirmation to the bot page if the editor no longer exists" do
      bot = Fabricate(:bot, interactive_bot: true)
      agent = Fabricate(:ai_agent, external_bot: true, user: bot)
      put "/admin/users/#{bot.id}/bot_roles/admin.json",
          params: {
            timeframe: "week",
            return_to: "ai_external_agent",
            return_id: agent.id,
          }
      token = Jobs::BotAdminConfirmationEmail.jobs.last.fetch("args").first.fetch("token")

      delete "/admin/plugins/discourse-ai/ai-agents/#{agent.id}.json?cancel_pending_admin=false"
      expect(response).to have_http_status(:no_content)
      get "/u/confirm-bot-admin/#{token}.json"
      expect(response.parsed_body.fetch("redirect_url")).to eq(
        "/admin/users/#{bot.id}/#{bot.username}",
      )
      post "/u/confirm-bot-admin/#{token}.json"
      expect(response.parsed_body.fetch("redirect_url")).to eq(
        "/admin/users/#{bot.id}/#{bot.username}",
      )
      expect(bot.reload).to be_admin
    end

    it "returns a surviving 2FA confirmation to the bot page if the editor no longer exists" do
      require "rotp"
      factor = Fabricate(:user_second_factor_totp, user: admin)
      bot = Fabricate(:bot, interactive_bot: true)
      agent = Fabricate(:ai_agent, external_bot: true, user: bot)
      grant_path = "/admin/users/#{bot.id}/bot_roles/admin.json"
      put grant_path,
          params: {
            timeframe: "week",
            return_to: "ai_external_agent",
            return_id: agent.id,
          }
      nonce = response.parsed_body.fetch("second_factor_challenge_nonce")
      get "/admin/plugins/discourse-ai/ai-agents/#{agent.id}/external.json"
      setup = response.parsed_body.dig("ai_agent", "setup")
      expect(setup.dig("bot_roles", "admin", "pending")).to be_nil
      expect(setup).to include(
        "pending_admin_confirmation" => false,
        "unfinished_admin_verification" => true,
      )

      delete "/admin/plugins/discourse-ai/ai-agents/#{agent.id}.json?cancel_pending_admin=false"
      expect(response).to have_http_status(:no_content)
      post "/session/2fa.json",
           params: {
             nonce:,
             second_factor_method: UserSecondFactor.methods[:totp],
             second_factor_token: ROTP::TOTP.new(factor.data).now,
           }
      expect(response).to have_http_status(:ok)

      put grant_path, params: { second_factor_nonce: nonce }
      expect(response).to have_http_status(:ok)
      expect(response.parsed_body.fetch("redirect_url")).to eq(
        "/admin/users/#{bot.id}/#{bot.username}",
      )
    end

    it "includes the managed roles in setup and optionally revokes them without revoking keys" do
      bot = Fabricate(:bot, interactive_bot: true)
      agent = Fabricate(:ai_agent, external_bot: true, user: bot)
      key = Fabricate(:api_key, user: bot, created_by: admin)
      put "/admin/users/#{bot.id}/bot_roles/moderator.json", params: { timeframe: "forever" }

      get "/admin/plugins/discourse-ai/ai-agents.json"
      listed = response.parsed_body.fetch("ai_agents").find { |item| item.fetch("id") == agent.id }
      expect(listed.fetch("setup")).not_to have_key("bot_roles")

      get "/admin/plugins/discourse-ai/ai-agents/#{agent.id}/external.json"
      expect(response.parsed_body.dig("ai_agent", "setup", "bot_roles", "moderator")).to include(
        "state" => "managed",
        "can_revoke" => true,
      )

      delete "/admin/plugins/discourse-ai/ai-agents/#{agent.id}.json?revoke_roles=true"
      expect(response).to have_http_status(:no_content)
      expect(bot.reload).not_to be_moderator
      expect(key.reload.revoked_at).to be_nil
    end

    it "revokes and logs only keys generated by the disconnected agent" do
      bot = Fabricate(:bot, interactive_bot: true)
      unrelated = Fabricate(:api_key, user: bot, scope_mode: :global)
      connect_external_bot(create_bot: false, user_id: bot.id)
      agent_id = response.parsed_body.dig("ai_agent", "id")
      generated_on_connect = ApiKey.with_key(response.parsed_body.fetch("generated_api_key")).sole
      post "/admin/plugins/discourse-ai/ai-agents/#{agent_id}/api-key.json"
      generated_later = ApiKey.with_key(response.parsed_body.fetch("generated_api_key")).sole
      generated_on_connect.update!(revoked_at: 1.day.ago)

      get "/admin/plugins/discourse-ai/ai-agents/#{agent_id}/external.json"
      expect(response.parsed_body.dig("ai_agent", "setup")).to include(
        "generated_keys" => 1,
        "api_keys" => {
          "active" => 2,
          "global" => 2,
          "last_used_at" => nil,
        },
      )

      delete "/admin/plugins/discourse-ai/ai-agents/#{agent_id}.json?revoke_api_keys=true"
      expect(response).to have_http_status(:no_content)
      expect(AiAgent.exists?(agent_id)).to eq(false)
      expect(bot.reload).to be_active
      expect(unrelated.reload.revoked_at).to be_nil
      expect(generated_on_connect.reload.revoked_at).to be_within(1.second).of(1.day.ago)
      expect(generated_later.reload.revoked_at).to be_present
      expect(
        UserHistory.where(
          acting_user_id: admin.id,
          action: UserHistory.actions[:api_key_update],
        ).pluck(:subject, :details),
      ).to contain_exactly(
        [generated_later.truncated_key, I18n.t("staff_action_logs.api_key.revoked")],
      )
    end

    it "leaves generated keys active by default and does not adopt them on reconnection" do
      connect_external_bot
      agent = AiAgent.find(response.parsed_body.dig("ai_agent", "id"))
      key = ApiKey.with_key(response.parsed_body.fetch("generated_api_key")).sole

      delete "/admin/plugins/discourse-ai/ai-agents/#{agent.id}.json"
      expect(response).to have_http_status(:no_content)
      expect(key.reload.revoked_at).to be_nil

      connect_external_bot(create_bot: false, user_id: agent.user_id, generate_api_key: false)
      expect(response).to have_http_status(:created)
      expect(response.parsed_body.dig("ai_agent", "setup", "generated_keys")).to eq(0)
    end

    def connect_external_bot(**attributes)
      post "/admin/plugins/discourse-ai/ai-agents.json",
           params: {
             ai_agent: {
               name: "Support bot",
               description: "Answers support questions",
               external_bot: true,
               create_bot: true,
               generate_api_key: true,
             }.merge(attributes),
           },
           as: :json
    end
  end

  describe "GET #index" do
    it "batches external bot role, key, and post status across the page" do
      agents =
        Array.new(3) do
          bot = Fabricate(:bot, interactive_bot: true)
          Fabricate(:api_key, user: bot, scope_mode: :global)
          agent = Fabricate(:ai_agent, external_bot: true, user: bot)
          bot.grant_admin!
          bot.bot_role_grants.create!(role: :admin, timeframe: "forever", granted_by: admin)
          agent
        end
      queries = track_sql_queries { get "/admin/plugins/discourse-ai/ai-agents.json" }
      expect(response).to have_http_status(:ok)
      expect(queries.grep(/FROM "bot_role_grants"/i).size).to eq(1)
      expect(queries.grep(/FROM "api_keys"/i).size).to eq(1)
      expect(queries.grep(/MAX\("posts"\."created_at"\).*FROM "posts"/i).size).to eq(1)
      expect(queries.grep(/FROM "plugin_store_rows"/i).size).to eq(1)
      external_agents = response.parsed_body["ai_agents"].select { |agent| agent["external_bot"] }
      expect(external_agents.map { |agent| agent["id"] }).to match_array(agents.map(&:id))
      expect(external_agents.map { |agent| agent.dig("setup", "bot_available") }).to all(eq(true))
      expect(external_agents.map { |agent| agent.dig("setup", "api_keys", "global") }).to eq(
        [1, 1, 1],
      )
    end

    it "reports tools loaded automatically by the post illustrator" do
      image_tool =
        Fabricate(
          :ai_tool,
          name: "Image generator",
          parameters: [{ name: "prompt", type: "string", description: "Prompt" }],
          script: "function invoke() { upload.create(); chain.setCustomRaw(); }",
        )
      Fabricate(:ai_tool, name: "Disabled image tool", enabled: false)
      Fabricate(:ai_tool, name: "Ordinary tool")

      get "/admin/plugins/discourse-ai/ai-agents.json"

      illustrator_id =
        DiscourseAi::Agents::Agent.system_agents[DiscourseAi::Agents::PostIllustrator]
      agents = response.parsed_body["ai_agents"].index_by { |agent| agent["id"] }
      expect(agents[illustrator_id]["automatic_image_tools"]).to eq(
        [{ "id" => image_tool.id, "name" => image_tool.name }],
      )
      expect(agents[ai_agent.id]).not_to have_key("automatic_image_tools")
    end

    it "marks shared tools that are turned off on the site as unavailable" do
      allow(DiscourseMcp::Tools::SourceSupport).to receive(:available?).and_return(false)

      get "/admin/plugins/discourse-ai/ai-agents.json"

      catalog_tools = response.parsed_body.dig("meta", "tools").index_by { |tool| tool["id"] }
      expect(catalog_tools.fetch("GetSourceVersion")["unavailable"]).to eq(true)
      expect(catalog_tools.fetch("ListReports")).not_to have_key("unavailable")
    end

    it "lists the tools each agent loads upfront for the cost estimate" do
      get "/admin/plugins/discourse-ai/ai-agents.json"

      assistant_id = DiscourseAi::Agents::Agent.system_agents[DiscourseAi::Agents::AdminAssistant]
      agents = response.parsed_body["ai_agents"].index_by { |agent| agent["id"] }
      expect(agents[assistant_id]["upfront_tools"]).to include(
        "SearchSettings",
        "ListUpcomingChanges",
      )
      expect(agents[ai_agent.id]["upfront_tools"]).to eq([])
    end

    it "offers uploaded document search in the tool catalog" do
      get "/admin/plugins/discourse-ai/ai-agents.json"

      expect(response.parsed_body.dig("meta", "tools")).to include(
        a_hash_including("id" => "SearchUploadedDocuments"),
      )
    end

    it "uses action names for category tools while keeping configured tool IDs" do
      configured_tools = ["ListCategories", ["GetCategory", {}, true], "EditCategory"]
      ai_agent.update!(tools: configured_tools)

      get "/admin/plugins/discourse-ai/ai-agents.json"

      catalog_tools = response.parsed_body.dig("meta", "tools").index_by { |tool| tool["id"] }
      expect(
        catalog_tools.values_at("ListCategories", "GetCategory", "EditCategory").pluck("name"),
      ).to eq(["List categories", "Get category settings", "Update category"])
      expect(catalog_tools.fetch("GetCategory")["help"]).to eq(
        "Read the settings of a category you manage by ID",
      )
      saved_agent = response.parsed_body["ai_agents"].find { |agent| agent["id"] == ai_agent.id }
      expect(saved_agent["tools"]).to eq(configured_tools)
    end

    it "returns a success response" do
      get "/admin/plugins/discourse-ai/ai-agents.json"
      expect(response).to be_successful

      expect(response.parsed_body["ai_agents"].length).to eq(AiAgent.count)

      expected_tool_count =
        DiscourseAi::Agents::Agent.all_available_tools.length +
          DiscourseAi::Completions::NativeTools.all.length
      expect(response.parsed_body["meta"]["tools"].length).to eq(expected_tool_count)
    end

    it "includes read_post and its configurable options in the tool catalog" do
      get "/admin/plugins/discourse-ai/ai-agents.json"

      tool = response.parsed_body.dig("meta", "tools").find { |item| item["id"] == "ReadPost" }
      expect(tool).to include("name" => "Read post", "help" => "Read one exact post on the forum")
      expect(tool["options"].keys).to contain_exactly("read_private", "max_invocations")
    end

    it "serializes configured subagent IDs, including disabled children" do
      child = Fabricate(:ai_agent, enabled: false)
      ai_agent.update!(subagent_ids: [child.id])

      get "/admin/plugins/discourse-ai/ai-agents.json"

      serialized = response.parsed_body["ai_agents"].find { |agent| agent["id"] == ai_agent.id }
      expect(serialized["subagent_ids"]).to eq([child.id])
      expect(serialized["subagent_tool_token_count"]).to be_positive
    end

    it "includes provider-native tools in the tools list" do
      get "/admin/plugins/discourse-ai/ai-agents.json"
      tools = response.parsed_body["meta"]["tools"]
      native_tool = tools.find { |t| t["id"] == "native-web_search" }
      native_fetch_tool = tools.find { |t| t["id"] == "native-web_fetch" }
      expect(native_tool).to be_present
      expect(native_tool["native"]).to eq(true)
      expect(native_fetch_tool).to be_present
      expect(native_fetch_tool["native"]).to eq(true)
    end

    it "includes external plugin tools in the tools list" do
      get "/admin/plugins/discourse-ai/ai-agents.json"
      tools = response.parsed_body["meta"]["tools"]
      tool_ids = tools.map { |t| t["id"] }
      expect(tool_ids).to include("RunSql")
    end

    it "includes token cost and on-demand eligibility for custom tools" do
      tool = Fabricate(:ai_tool, enabled: true, script: "function invoke() { return 'test'; }")

      get "/admin/plugins/discourse-ai/ai-agents.json"
      expect(response).to be_successful

      tools = response.parsed_body["meta"]["tools"].index_by { |entry| entry["id"] }
      expect(tools["custom-#{tool.id}"]).to include(
        "token_count" => be_a(Integer).and(be_positive),
        "deferable" => true,
      )
      expect(tools["Search"]).to include("deferable" => false)
    end

    it "sideloads llms" do
      get "/admin/plugins/discourse-ai/ai-agents.json"
      expect(response).to be_successful

      expect(response.parsed_body["meta"]["llms"]).to eq(
        [
          {
            id: llm_model.id,
            name: llm_model.display_name,
            vision_enabled: llm_model.vision_enabled,
            vision_mode: "disabled",
            agent_image_capable: false,
            supported_native_tools: [],
          }.stringify_keys,
        ],
      )
    end

    it "returns tool options with each tool" do
      agent1 = Fabricate(:ai_agent, name: "search1", tools: ["SearchCommand"])
      agent2 =
        Fabricate(
          :ai_agent,
          name: "search2",
          tools: [["SearchCommand", { base_query: "test" }, true]],
          allow_topic_mentions: true,
          allow_personal_messages: true,
          allow_chat_channel_mentions: true,
          allow_chat_direct_messages: true,
          default_llm_id: llm_model.id,
          forced_tool_count: 2,
        )
      agent2.create_user!

      get "/admin/plugins/discourse-ai/ai-agents.json"
      expect(response).to be_successful

      serializer_agent1 = response.parsed_body["ai_agents"].find { |p| p["id"] == agent1.id }
      serializer_agent2 = response.parsed_body["ai_agents"].find { |p| p["id"] == agent2.id }

      expect(serializer_agent2["allow_topic_mentions"]).to eq(true)
      expect(serializer_agent2["allow_personal_messages"]).to eq(true)
      expect(serializer_agent2["allow_chat_channel_mentions"]).to eq(true)
      expect(serializer_agent2["allow_chat_direct_messages"]).to eq(true)

      expect(serializer_agent2["default_llm_id"]).to eq(llm_model.id)
      expect(serializer_agent2).not_to have_key("question_consolidator_llm_id")
      expect(serializer_agent2["user_id"]).to eq(agent2.user_id)
      expect(serializer_agent2["can_have_bot_user"]).to eq(true)
      expect(serializer_agent2["user"]["id"]).to eq(agent2.user_id)
      expect(serializer_agent2["forced_tool_count"]).to eq(2)

      tools = response.parsed_body["meta"]["tools"]
      search_tool = tools.find { |c| c["id"] == "Search" }

      expect(search_tool["help"]).to eq(I18n.t("discourse_ai.ai_bot.tool_help.search"))
      expect(search_tool["token_count"]).to be_a(Integer)
      expect(search_tool["token_count"]).to be > 0

      expect(search_tool["options"]).to eq(
        {
          "base_query" => {
            "type" => "string",
            "name" => I18n.t("discourse_ai.ai_bot.tool_options.search.base_query.name"),
            "description" =>
              I18n.t("discourse_ai.ai_bot.tool_options.search.base_query.description"),
          },
          "max_results" => {
            "type" => "integer",
            "name" => I18n.t("discourse_ai.ai_bot.tool_options.search.max_results.name"),
            "description" =>
              I18n.t("discourse_ai.ai_bot.tool_options.search.max_results.description"),
          },
          "search_private" => {
            "type" => "boolean",
            "name" => I18n.t("discourse_ai.ai_bot.tool_options.search.search_private.name"),
            "description" =>
              I18n.t("discourse_ai.ai_bot.tool_options.search.search_private.description"),
          },
          "ignore_user_filter" => {
            "type" => "boolean",
            "name" => I18n.t("discourse_ai.ai_bot.tool_options.search.ignore_user_filter.name"),
            "description" =>
              I18n.t("discourse_ai.ai_bot.tool_options.search.ignore_user_filter.description"),
          },
          "absolute_urls" => {
            "type" => "boolean",
            "name" => I18n.t("discourse_ai.ai_bot.tool_options.search.absolute_urls.name"),
            "description" =>
              I18n.t("discourse_ai.ai_bot.tool_options.search.absolute_urls.description"),
          },
          "max_invocations" => {
            "type" => "integer",
            "name" => I18n.t("discourse_ai.ai_bot.tool_options.search.max_invocations.name"),
            "description" =>
              I18n.t("discourse_ai.ai_bot.tool_options.search.max_invocations.description"),
          },
        },
      )

      expect(serializer_agent1["tools"]).to eq(["SearchCommand"])
      expect(serializer_agent2["tools"]).to eq(
        [["SearchCommand", { "base_query" => "test" }, true]],
      )
    end

    it "includes configured mcp servers in meta" do
      Fabricate(:ai_mcp_server, name: "Jira")
      DiscourseAi::Mcp::ToolRegistry.stubs(:tool_definitions_for).returns(
        [{ "name" => "search_issues", "description" => "Search issues", "inputSchema" => {} }],
      )

      get "/admin/plugins/discourse-ai/ai-agents.json"

      expect(response).to be_successful
      expect(response.parsed_body["meta"]["mcp_servers"]).to include(
        a_hash_including(
          "name" => "Jira",
          "tool_count" => 1,
          "token_count" => an_instance_of(Integer),
          "available_for_agent" => true,
          "tools" => [a_hash_including("name" => "search_issues")],
        ),
      )
    end

    it "includes selected MCP tool metadata in the serialized agent" do
      server = Fabricate(:ai_mcp_server, name: "Jira")
      ai_agent.ai_mcp_servers << server
      ai_agent
        .ai_agent_mcp_servers
        .find_by!(ai_mcp_server_id: server.id)
        .update!(selected_tool_names: ["search_issues"])
      DiscourseAi::Mcp::ToolRegistry.stubs(:tool_definitions_for).returns(
        [{ "name" => "search_issues", "description" => "Search issues", "inputSchema" => {} }],
      )

      get "/admin/plugins/discourse-ai/ai-agents/#{ai_agent.id}/edit.json"

      expect(response).to be_successful
      expect(response.parsed_body.dig("ai_agent", "mcp_servers")).to include(
        a_hash_including(
          "name" => "Jira",
          "tool_count" => 1,
          "token_count" => an_instance_of(Integer),
          "selected_tool_names" => ["search_issues"],
          "selected_tool_count" => 1,
          "selected_token_count" => an_instance_of(Integer),
        ),
      )
      expect(response.parsed_body.dig("ai_agent", "mcp_server_tool_names")).to eq(
        { server.id.to_s => ["search_issues"] },
      )
    end

    context "with translations" do
      before do
        SiteSetting.default_locale = "fr"

        TranslationOverride.upsert!(
          SiteSetting.default_locale,
          "discourse_ai.ai_bot.agents.general.name",
          "Général",
        )
        TranslationOverride.upsert!(
          SiteSetting.default_locale,
          "discourse_ai.ai_bot.agents.general.description",
          "Général Description",
        )
      end

      it "returns localized agent names and descriptions" do
        get "/admin/plugins/discourse-ai/ai-agents.json"

        id = DiscourseAi::Agents::Agent.system_agents[DiscourseAi::Agents::General]
        agent = response.parsed_body["ai_agents"].find { |p| p["id"] == id }

        expect(agent["name"]).to eq("Général")
        expect(agent["description"]).to eq("Général Description")
      end
    end
  end

  describe "GET #edit" do
    it "returns a success response" do
      get "/admin/plugins/discourse-ai/ai-agents/#{ai_agent.id}/edit.json"
      expect(response).to be_successful
      expect(response.parsed_body["ai_agent"]["name"]).to eq(ai_agent.name)
    end

    it "supports ai-agents edit endpoint and payload root" do
      get "/admin/plugins/discourse-ai/ai-agents/#{ai_agent.id}/edit.json"
      expect(response).to be_successful
      expect(response.parsed_body["ai_agent"]["name"]).to eq(ai_agent.name)
    end

    it "includes rag uploads for each agent" do
      upload = Fabricate(:upload)
      RagDocumentFragment.link_target_and_uploads(ai_agent, [upload.id])

      get "/admin/plugins/discourse-ai/ai-agents/#{ai_agent.id}/edit.json"
      expect(response).to be_successful

      serialized_agent = response.parsed_body["ai_agent"]

      expect(serialized_agent.dig("rag_uploads", 0, "id")).to eq(upload.id)
      expect(serialized_agent.dig("rag_uploads", 0, "original_filename")).to eq(
        upload.original_filename,
      )
    end
  end

  describe "POST #create" do
    context "with valid params" do
      let(:valid_attributes) do
        ai_mcp_server = Fabricate(:ai_mcp_server, name: "Jira")
        DiscourseAi::Mcp::ToolRegistry.stubs(:tool_definitions_for).returns(
          [{ "name" => "search_issues", "description" => "Search issues" }],
        )

        {
          name: "superbot",
          description: "Assists with tasks",
          system_prompt: "you are a helpful bot",
          tools: [["search", { "base_query" => "test" }, true]],
          top_p: 0.1,
          temperature: 0.5,
          thinking_effort: "high",
          allow_topic_mentions: true,
          allow_personal_messages: true,
          allow_chat_channel_mentions: true,
          allow_chat_direct_messages: true,
          default_llm_id: llm_model.id,
          forced_tool_count: 2,
          mcp_server_ids: [ai_mcp_server.id],
          mcp_server_tool_names: {
            ai_mcp_server.id.to_s => ["search_issues"],
          },
          max_turn_tokens: 5000,
          compression_threshold: 80,
          response_format: [{ key: "summary", type: "string" }],
          examples: [%w[user_msg1 assistant_msg1], %w[user_msg2 assistant_msg2]],
        }
      end

      it "creates a new AiAgent" do
        SiteSetting.ai_bot_enabled = true

        expect {
          post "/admin/plugins/discourse-ai/ai-agents.json",
               params: { ai_agent: valid_attributes }.to_json,
               headers: {
                 "CONTENT_TYPE" => "application/json",
               }

          expect(response).to be_successful
          agent_json = response.parsed_body["ai_agent"]

          expect(agent_json["name"]).to eq("superbot")
          expect(agent_json["top_p"]).to eq(0.1)
          expect(agent_json["temperature"]).to eq(0.5)
          expect(agent_json["thinking_effort"]).to eq("high")
          expect(agent_json["default_llm_id"]).to eq(llm_model.id)
          expect(agent_json["forced_tool_count"]).to eq(2)
          expect(agent_json["max_turn_tokens"]).to eq(5000)

          expect(agent_json["allow_topic_mentions"]).to eq(true)
          expect(agent_json["allow_personal_messages"]).to eq(true)
          expect(agent_json["allow_chat_channel_mentions"]).to eq(true)
          expect(agent_json["allow_chat_direct_messages"]).to eq(true)
          expect(agent_json).not_to have_key("question_consolidator_llm_id")
          expect(agent_json["response_format"].map { |rf| rf["key"] }).to contain_exactly("summary")
          expect(agent_json["examples"]).to eq(valid_attributes[:examples])

          agent = AiAgent.find(agent_json["id"])

          expect(agent.tools).to eq([["search", { "base_query" => "test" }, true]])
          expect(agent.user).to be_present
          expect(agent_json["user_id"]).to eq(agent.user_id)
          expect(agent_json["user"]["id"]).to eq(agent.user_id)
          expect(agent.ai_mcp_servers.pluck(:name)).to eq(["Jira"])
          expect(agent.ai_agent_mcp_servers.first.selected_tool_names).to eq(["search_issues"])
          expect(agent.top_p).to eq(0.1)
          expect(agent.temperature).to eq(0.5)
          expect(agent.thinking_effort).to eq("high")
        }.to change(AiAgent, :count).by(1)
      end

      it "creates a conversational agent without a user while the bot is disabled" do
        SiteSetting.ai_bot_enabled = false

        expect do
          post "/admin/plugins/discourse-ai/ai-agents.json",
               params: {
                 ai_agent: valid_attributes,
               },
               as: :json
        end.not_to change(User, :count)

        expect(response).to have_http_status(:created)
        agent = AiAgent.find(response.parsed_body.dig("ai_agent", "id"))
        expect(agent.allow_personal_messages).to eq(true)
        expect(agent.user_id).to be_nil
        expect(response.parsed_body.dig("ai_agent", "user_id")).to be_nil
      end

      it "blocks creation while AI is disabled" do
        SiteSetting.discourse_ai_enabled = false

        expect do
          post "/admin/plugins/discourse-ai/ai-agents.json",
               params: {
                 ai_agent: valid_attributes,
               },
               as: :json
        end.not_to change(AiAgent, :count)

        expect(response).to have_http_status(:not_found)
      end

      it "creates with ai_agent payload on ai-agents endpoint" do
        expect {
          post "/admin/plugins/discourse-ai/ai-agents.json",
               params: { ai_agent: valid_attributes }.to_json,
               headers: {
                 "CONTENT_TYPE" => "application/json",
               }

          expect(response).to be_successful
          expect(response.parsed_body.dig("ai_agent", "name")).to eq("superbot")
        }.to change(AiAgent, :count).by(1)
      end

      it "logs staff action when creating a agent" do
        # Create the agent
        post "/admin/plugins/discourse-ai/ai-agents.json",
             params: { ai_agent: valid_attributes }.to_json,
             headers: {
               "CONTENT_TYPE" => "application/json",
             }

        expect(response).to be_successful

        # Now verify the log was created with the right subject
        history =
          UserHistory.where(
            action: UserHistory.actions[:custom_staff],
            custom_type: "create_ai_agent",
          ).last
        expect(history).to be_present
        expect(history.subject).to eq("superbot") # Verify subject is set to name
      end
    end

    context "with invalid params" do
      it "renders a JSON response with errors for the new ai_agent" do
        post "/admin/plugins/discourse-ai/ai-agents.json", params: { ai_agent: { foo: "" } } # invalid attribute
        expect(response).to have_http_status(:unprocessable_entity)
        expect(response.content_type).to include("application/json")
      end
    end
  end

  describe "POST #create_user" do
    it "explicitly creates a user for the agent while the bot is disabled" do
      SiteSetting.ai_bot_enabled = false

      expect do
        post "/admin/plugins/discourse-ai/ai-agents/#{ai_agent.id}/create-user.json"
      end.to change(User, :count).by(1)
      ai_agent.reload

      expect(response).to be_successful
      expect(response.parsed_body["user"]["id"]).to eq(ai_agent.user_id)
    end

    it "blocks explicit creation while AI is disabled" do
      SiteSetting.discourse_ai_enabled = false

      expect do
        post "/admin/plugins/discourse-ai/ai-agents/#{ai_agent.id}/create-user.json"
      end.not_to change(User, :count)

      expect(response).to have_http_status(:not_found)
      expect(ai_agent.reload.user_id).to be_nil
    end

    it "refuses for system agents that are never talked to" do
      locale_detector =
        AiAgent.find(DiscourseAi::Agents::Agent.system_agents[DiscourseAi::Agents::LocaleDetector])

      post "/admin/plugins/discourse-ai/ai-agents/#{locale_detector.id}/create-user.json"

      expect(response.status).to eq(403)
      expect(locale_detector.reload.user_id).to eq(nil)
    end
  end

  describe "PUT #update" do
    it "preserves RAG uploads and indexed content when changing priority" do
      upload = Fabricate(:upload)
      RagDocumentFragment.link_target_and_uploads(ai_agent, [upload.id])
      fragment = Fabricate(:rag_document_fragment, target: ai_agent, upload:)

      expect_not_enqueued_with(job: :digest_rag_upload) do
        put "/admin/plugins/discourse-ai/ai-agents/#{ai_agent.id}.json",
            params: {
              ai_agent: {
                priority: true,
              },
            },
            as: :json
      end

      expect(response).to have_http_status(:ok)
      expect(ai_agent.reload.priority).to eq(true)
      expect(ai_agent.uploads.pluck(:id)).to eq([upload.id])
      expect(RagDocumentFragment.exists?(fragment.id)).to eq(true)
      expect(response.parsed_body.dig("ai_agent", "rag_uploads").map { |item| item["id"] }).to eq(
        [upload.id],
      )
    end

    it "reindexes retained RAG uploads when changing chunk settings without an upload list" do
      upload = Fabricate(:upload)
      UploadReference.ensure_exist!(target: ai_agent, upload_ids: [upload.id])

      %i[rag_chunk_tokens rag_chunk_overlap_tokens].each do |setting|
        fragment = Fabricate(:rag_document_fragment, target: ai_agent, upload:)

        expect_enqueued_with(
          job: :digest_rag_upload,
          args: {
            target_id: ai_agent.id,
            target_type: "AiAgent",
            upload_id: upload.id,
          },
        ) do
          put "/admin/plugins/discourse-ai/ai-agents/#{ai_agent.id}.json",
              params: {
                ai_agent: {
                  setting => ai_agent.public_send(setting) + 1,
                },
              },
              as: :json
        end

        expect(response).to have_http_status(:ok)
        expect(ai_agent.reload.uploads.pluck(:id)).to eq([upload.id])
        expect(RagDocumentFragment.exists?(fragment.id)).to eq(false)
      end
    end

    context "with indexed RAG uploads" do
      fab!(:indexed_upload, :upload)

      before do
        UploadReference.ensure_exist!(target: ai_agent, upload_ids: [indexed_upload.id])
        fragment = Fabricate(:rag_document_fragment, target: ai_agent, upload: indexed_upload)
        DiscourseAi::Embeddings::Schema.for(RagDocumentFragment).store(
          fragment,
          [0.1] * embedding_definition.dimensions,
          "digest",
        )
      end

      it "does not reindex uploads when saving an unchanged upload list" do
        expect_not_enqueued_with(job: :digest_rag_upload) do
          put "/admin/plugins/discourse-ai/ai-agents/#{ai_agent.id}.json",
              params: {
                ai_agent: {
                  rag_uploads: [{ id: indexed_upload.id }],
                },
              },
              as: :json
        end

        expect(response).to have_http_status(:ok)
      end

      it "only indexes newly added uploads" do
        new_upload = Fabricate(:upload)

        put "/admin/plugins/discourse-ai/ai-agents/#{ai_agent.id}.json",
            params: {
              ai_agent: {
                rag_uploads: [{ id: indexed_upload.id }, { id: new_upload.id }],
              },
            },
            as: :json

        expect(response).to have_http_status(:ok)
        expect(
          Jobs::DigestRagUpload.jobs.map { |job| job["args"].first["upload_id"] },
        ).to contain_exactly(new_upload.id)
      end

      it "reindexes uploads when the chunk settings change" do
        expect_enqueued_with(
          job: :digest_rag_upload,
          args: {
            target_id: ai_agent.id,
            target_type: "AiAgent",
            upload_id: indexed_upload.id,
          },
        ) do
          put "/admin/plugins/discourse-ai/ai-agents/#{ai_agent.id}.json",
              params: {
                ai_agent: {
                  rag_chunk_tokens: ai_agent.rag_chunk_tokens + 1,
                  rag_uploads: [{ id: indexed_upload.id }],
                },
              },
              as: :json
        end

        expect(response).to have_http_status(:ok)
      end
    end

    it "removes RAG uploads and indexed content when the upload list is explicitly cleared" do
      upload = Fabricate(:upload)
      RagDocumentFragment.link_target_and_uploads(ai_agent, [upload.id])
      fragment = Fabricate(:rag_document_fragment, target: ai_agent, upload:)

      put "/admin/plugins/discourse-ai/ai-agents/#{ai_agent.id}.json",
          params: {
            ai_agent: {
              rag_uploads: [],
            },
          },
          as: :json

      expect(response).to have_http_status(:ok)
      expect(ai_agent.reload.uploads).to be_empty
      expect(RagDocumentFragment.exists?(fragment.id)).to eq(false)
      expect(response.parsed_body.dig("ai_agent", "rag_uploads")).to eq([])
    end

    it "serializes upload list saves, source refreshes, and promotion on the same agent" do
      agent_id = DiscourseAi::Agents::Agent.system_agents.fetch(DiscourseAi::Agents::General)
      upload = Fabricate(:upload)
      source =
        RagDocumentSource.create!(
          target: AiAgent.find(agent_id),
          url: "https://example.com/kb",
          pending_upload: upload,
        )
      fragment = Fabricate(:rag_document_fragment, target: source.target, upload:)
      DiscourseAi::Embeddings::Schema.for(RagDocumentFragment).store(
        fragment,
        [0.1] * embedding_definition.dimensions,
        "digest",
      )
      save_uploads = -> do
        put "/admin/plugins/discourse-ai/ai-agents/#{agent_id}.json",
            params: {
              ai_agent: {
                rag_uploads: [],
              },
            },
            as: :json
      end

      stub_request(:get, source.url).to_return(
        status: 200,
        headers: {
          "Content-Type" => "text/plain",
        },
        body: "Replacement knowledge",
      )
      refresh = -> { DiscourseAi::Rag::DocumentSourceRefresher.refresh(source.reload) }

      PG.connect(AiAgent.connection.raw_connection.conninfo_hash.compact_blank) do |observer|
        probe = "SELECT id FROM ai_agents WHERE id = $1 FOR UPDATE NOWAIT"
        [save_uploads, refresh, -> { source.promote_pending_upload!(upload) }].each do |operation|
          expect(observer.exec_params(probe, [agent_id]).ntuples).to eq(1)
          AiAgent.transaction(requires_new: true) do
            operation.call
            expect { observer.exec_params(probe, [agent_id]) }.to raise_error(PG::LockNotAvailable)
            raise ActiveRecord::Rollback
          end
        end
      end

      source.promote_pending_upload!(upload)
      save_uploads.call

      expect(response).to have_http_status(:ok)
      expect(source.target.uploads).to include(upload)
      expect(RagDocumentFragment.exists?(fragment.id)).to eq(true)
    end

    context "with a URL source next to a manual upload" do
      fab!(:manual_upload) { Fabricate(:upload, extension: "txt") }

      let(:embedding) { [0.1] * embedding_definition.dimensions }
      let(:agent_url) { "/admin/plugins/discourse-ai/ai-agents/#{ai_agent.id}.json" }
      let(:source) { RagDocumentSource.create!(target: ai_agent, url: "https://example.com/kb") }
      let(:manual_fragment) do
        Fabricate(:rag_document_fragment, target: ai_agent, upload: manual_upload)
      end

      before do
        stub_request(:post, embedding_definition.url).to_return(
          status: 200,
          body: JSON.dump(embedding),
        )
        DiscourseAi::Rag::WebPageFetcher.stubs(:fetch).returns(
          not_modified: false,
          url: "https://example.com/kb",
          text: "Knowledge from the URL source.",
          etag: nil,
          last_modified: nil,
        )

        UploadReference.ensure_exist!(target: ai_agent, upload_ids: [manual_upload.id])
        DiscourseAi::Embeddings::Schema.for(RagDocumentFragment).store(
          manual_fragment,
          embedding,
          "digest",
        )
      end

      def digest(upload)
        Jobs::DigestRagUpload.new.execute(
          upload_id: upload.id,
          target_id: ai_agent.id,
          target_type: "AiAgent",
        )
      end

      def refresh_source
        DiscourseAi::Rag::DocumentSourceRefresher.refresh(source)
        source.reload.pending_upload.tap { |upload| digest(upload) }
      end

      def generate_embeddings
        Jobs::GenerateRagEmbeddings.jobs.each do |job|
          Jobs::GenerateRagEmbeddings.new.execute(job["args"].first.symbolize_keys)
        end
        Jobs::GenerateRagEmbeddings.jobs.clear
      end

      it "keeps the manual upload attached after the source is promoted" do
        source_upload = refresh_source
        generate_embeddings
        expect(source.reload.upload_id).to eq(source_upload.id)

        get "/admin/plugins/discourse-ai/ai-agents/#{ai_agent.id}/edit.json"

        rag_uploads = response.parsed_body.dig("ai_agent", "rag_uploads")
        expect(rag_uploads.map { |upload| upload["id"] }).to eq([manual_upload.id])

        put agent_url,
            params: {
              ai_agent: {
                rag_uploads: rag_uploads.map { |upload| { id: upload["id"] } },
                rag_chunk_tokens: ai_agent.rag_chunk_tokens,
                rag_chunk_overlap_tokens: ai_agent.rag_chunk_overlap_tokens,
              },
            },
            as: :json

        expect(response).to have_http_status(:ok)
        expect(RagDocumentFragment.exists?(manual_fragment.id)).to eq(true)
        expect(ai_agent.reload.uploads.pluck(:id)).to contain_exactly(
          manual_upload.id,
          source_upload.id,
        )
      end

      it "keeps a single pending digest when the agent is saved before indexing starts" do
        DiscourseAi::Rag::DocumentSourceRefresher.refresh(source)
        pending_upload_id = source.reload.pending_upload_id

        put agent_url, params: { ai_agent: { rag_uploads: [{ id: manual_upload.id }] } }, as: :json

        expect(response).to have_http_status(:ok)
        pending_jobs =
          Jobs::DigestRagUpload.jobs.select do |job|
            job["args"].first["upload_id"] == pending_upload_id
          end
        expect(pending_jobs.size).to eq(1)
      end

      it "finishes indexing the source when the agent is saved during a refresh" do
        pending_upload = refresh_source

        put agent_url, params: { ai_agent: { rag_uploads: [{ id: manual_upload.id }] } }, as: :json

        expect(response).to have_http_status(:ok)
        expect(RagDocumentFragment.where(target: ai_agent, upload: pending_upload)).to exist

        generate_embeddings

        expect(source.reload).to have_attributes(
          upload_id: pending_upload.id,
          pending_upload_id: nil,
          indexing_status: "indexed",
        )
      end

      it "queues one digest per upload when a refresh reuses the active upload" do
        source_upload = refresh_source
        generate_embeddings
        expect(refresh_source.id).to eq(source_upload.id)
        expect(source.reload).to have_attributes(
          upload_id: source_upload.id,
          pending_upload_id: source_upload.id,
        )
        Jobs::DigestRagUpload.jobs.clear

        put agent_url,
            params: {
              ai_agent: {
                rag_chunk_tokens: ai_agent.rag_chunk_tokens + 1,
              },
            },
            as: :json

        expect(response).to have_http_status(:ok)
        expect(
          Jobs::DigestRagUpload.jobs.map { |job| job["args"].first["upload_id"] },
        ).to contain_exactly(source_upload.id, manual_upload.id)
      end

      it "digests the source again when the chunk settings change during a refresh" do
        pending_upload = refresh_source

        expect_enqueued_with(job: :digest_rag_upload, args: { upload_id: pending_upload.id }) do
          put agent_url,
              params: {
                ai_agent: {
                  rag_chunk_tokens: ai_agent.rag_chunk_tokens + 1,
                },
              },
              as: :json
        end
        expect(response).to have_http_status(:ok)

        digest(pending_upload)
        generate_embeddings

        expect(source.reload).to have_attributes(
          upload_id: pending_upload.id,
          indexing_status: "indexed",
        )
      end
    end

    it "synchronizes the bot account activation when saving the enabled toggle" do
      bot = ai_agent.create_user!

      [false, true].each do |enabled|
        put "/admin/plugins/discourse-ai/ai-agents/#{ai_agent.id}.json",
            params: {
              ai_agent: {
                enabled:,
              },
            }

        expect(response).to have_http_status(:ok)
        expect(ai_agent.reload.enabled).to eq(enabled)
        expect(bot.reload.active).to eq(enabled)
        expect(ai_agent.user_id).to eq(bot.id)
      end
    end

    it "preserves RAG attachments during User API key updates" do
      DiscourseAi::Embeddings.stubs(:enabled?).returns(false)
      chunk_settings = {
        rag_chunk_tokens: ai_agent.rag_chunk_tokens,
        rag_chunk_overlap_tokens: ai_agent.rag_chunk_overlap_tokens,
      }
      upload = Fabricate(:upload)
      source =
        RagDocumentSource.create!(target: ai_agent, url: "https://example.com/docs", upload: upload)
      UploadReference.ensure_exist!(target: ai_agent, upload_ids: [upload.id])
      fragment = Fabricate(:rag_document_fragment, target: ai_agent, upload:)
      key = Fabricate(:user_api_key, user: admin, scopes: [UserApiKeyScope.new(name: "write")])

      put "/admin/plugins/discourse-ai/ai-agents/#{ai_agent.id}.json",
          params: {
            ai_agent: {
              name: "UpdatedByUserAPI",
              rag_uploads: [],
              rag_chunk_tokens: chunk_settings[:rag_chunk_tokens] + 1,
              rag_chunk_overlap_tokens: chunk_settings[:rag_chunk_overlap_tokens] + 1,
              rag_document_sources_attributes: [
                { id: source.id, _destroy: true },
                { url: "https://example.com/new" },
              ],
            },
          },
          headers: {
            "User-Api-Key" => key.key,
          }

      expect(response).to have_http_status(:ok)
      expect(ai_agent.reload.name).to eq("UpdatedByUserAPI")
      expect(ai_agent.rag_document_sources.pluck(:id)).to eq([source.id])
      expect(source.reload.upload_id).to eq(upload.id)
      expect(ai_agent.uploads.pluck(:id)).to eq([upload.id])
      expect(RagDocumentFragment.exists?(fragment.id)).to eq(true)
      expect(ai_agent).to have_attributes(chunk_settings)
    end

    context "with scoped api key" do
      it "preserves URL-backed RAG sources during scoped updates" do
        upload = Fabricate(:upload)
        source =
          RagDocumentSource.create!(
            target: ai_agent,
            url: "https://example.com/docs",
            upload: upload,
          )
        other_source = RagDocumentSource.create!(target: ai_agent, url: "https://example.com/other")
        UploadReference.ensure_exist!(target: ai_agent, upload_ids: [upload.id])
        fragment = Fabricate(:rag_document_fragment, target: ai_agent, upload:)
        api_key = Fabricate(:api_key, user: admin, created_by: admin)
        ApiKeyScope.create!(resource: "ai", action: "update_agents", api_key_id: api_key.id)

        put "/admin/plugins/discourse-ai/ai-agents/#{ai_agent.id}.json",
            params: {
              ai_agent: {
                name: "UpdatedByAPI",
                rag_document_sources_attributes: [
                  { id: source.id, _destroy: true },
                  {
                    id: other_source.id,
                    url: "https://example.com/changed",
                    refresh_interval_hours: 48,
                  },
                  { url: "https://example.com/new" },
                ],
              },
            },
            headers: {
              "Api-Key" => api_key.key,
              "Api-Username" => admin.username,
            }

        expect(response).to have_http_status(:ok)
        expect(ai_agent.reload.name).to eq("UpdatedByAPI")
        expect(ai_agent.rag_document_sources.pluck(:id)).to contain_exactly(
          source.id,
          other_source.id,
        )
        expect(source.reload.upload_id).to eq(upload.id)
        expect(other_source.reload.url).to eq("https://example.com/other")
        expect(other_source.refresh_interval_hours).to eq(24)
        expect(ai_agent.uploads.pluck(:id)).to eq([upload.id])
        expect(RagDocumentFragment.exists?(fragment.id)).to eq(true)
      end

      it "allows updates with a properly scoped API key while preserving RAG attachments" do
        DiscourseAi::Embeddings.stubs(:enabled?).returns(false)
        chunk_settings = {
          rag_chunk_tokens: ai_agent.rag_chunk_tokens,
          rag_chunk_overlap_tokens: ai_agent.rag_chunk_overlap_tokens,
        }
        upload = Fabricate(:upload)
        UploadReference.ensure_exist!(target: ai_agent, upload_ids: [upload.id])
        fragment = Fabricate(:rag_document_fragment, target: ai_agent, upload:)
        api_key = Fabricate(:api_key, user: admin, created_by: admin)

        scope =
          ApiKeyScope.create!(
            resource: "ai",
            action: "update_agents",
            api_key_id: api_key.id,
            allowed_parameters: {
            },
          )

        put "/admin/plugins/discourse-ai/ai-agents/#{ai_agent.id}.json",
            params: {
              ai_agent: {
                name: "UpdatedByAPI",
                description: "Updated via API key",
                rag_uploads: [],
                rag_chunk_tokens: chunk_settings[:rag_chunk_tokens] + 1,
                rag_chunk_overlap_tokens: chunk_settings[:rag_chunk_overlap_tokens] + 1,
              },
            },
            headers: {
              "Api-Key" => api_key.key,
              "Api-Username" => admin.username,
            }

        expect(response).to have_http_status(:ok)
        ai_agent.reload
        expect(ai_agent.name).to eq("UpdatedByAPI")
        expect(ai_agent.description).to eq("Updated via API key")
        expect(ai_agent.uploads.pluck(:id)).to eq([upload.id])
        expect(RagDocumentFragment.exists?(fragment.id)).to eq(true)
        expect(ai_agent).to have_attributes(chunk_settings)

        scope.update!(action: "fake")

        put "/admin/plugins/discourse-ai/ai-agents/#{ai_agent.id}.json",
            params: {
              ai_agent: {
                name: "UpdatedByAPI 2",
                description: "Updated via API key",
              },
            },
            headers: {
              "Api-Key" => api_key.key,
              "Api-Username" => admin.username,
            }

        expect(response).not_to have_http_status(:ok)
      end
    end

    it "logs spam model changes made through the configured agent" do
      original_model = Fabricate(:seeded_model)
      AiModerationSetting.create!(
        setting_type: :spam,
        ai_agent: ai_agent,
        llm_model: original_model,
      )

      expect do
        put "/admin/plugins/discourse-ai/ai-agents/#{ai_agent.id}.json",
            params: {
              ai_agent: {
                default_llm_id: llm_model.id,
              },
            }
      end.to change { UserHistory.where(custom_type: "update_ai_spam_settings").count }.by(1)

      expect(response).to have_http_status(:ok)
      expect(AiModerationSetting.spam.llm_model_id).to eq(llm_model.id)
      history = UserHistory.where(custom_type: "update_ai_spam_settings").last
      expect(history.acting_user_id).to eq(admin.id)
      expect(history.subject).to eq(I18n.t("discourse_ai.spam_detection.logging_subject"))
      expect(history.details).to include(
        "llm_model_id: #{original_model.display_name} → #{llm_model.display_name}",
      )
    end

    it "does not log a spam model change when clearing the agent's default" do
      ai_agent.update!(default_llm_id: llm_model.id)
      AiModerationSetting.create!(setting_type: :spam, ai_agent: ai_agent, llm_model: llm_model)

      expect do
        put "/admin/plugins/discourse-ai/ai-agents/#{ai_agent.id}.json",
            params: {
              ai_agent: {
                default_llm_id: nil,
              },
            }
      end.not_to change { UserHistory.where(custom_type: "update_ai_spam_settings").count }

      expect(response).to have_http_status(:ok)
    end

    it "updates conversational entry points without creating a user while the bot is disabled" do
      SiteSetting.ai_bot_enabled = false

      expect do
        put "/admin/plugins/discourse-ai/ai-agents/#{ai_agent.id}.json",
            params: {
              ai_agent: {
                allow_personal_messages: true,
                allow_topic_mentions: true,
                allow_chat_direct_messages: true,
                allow_chat_channel_mentions: true,
                default_llm_id: llm_model.id,
                force_default_llm: true,
              },
            }
      end.not_to change(User, :count)

      expect(response).to have_http_status(:ok)
      expect(ai_agent.reload.force_default_llm).to eq(true)
      expect(ai_agent.user_id).to be_nil
      expect(response.parsed_body.dig("ai_agent", "user_id")).to be_nil
    end

    it "creates a missing bot user when forcing the default LLM" do
      SiteSetting.ai_bot_enabled = true
      agent = Fabricate(:ai_agent, name: "test_bot2", user_id: nil, default_llm_id: llm_model.id)

      put "/admin/plugins/discourse-ai/ai-agents/#{agent.id}.json",
          params: {
            ai_agent: {
              force_default_llm: true,
            },
          }

      expect(response).to have_http_status(:ok)
      agent.reload
      expect(agent.user).to be_present
      expect(response.parsed_body.dig("ai_agent", "user", "id")).to eq(agent.user_id)
    end

    it "creates a missing bot user when enabling mention/chat entry points" do
      SiteSetting.ai_bot_enabled = true
      %i[
        allow_topic_mentions
        allow_chat_direct_messages
        allow_chat_channel_mentions
      ].each do |field|
        agent =
          Fabricate(:ai_agent, name: "#{field}_bot", user_id: nil, default_llm_id: llm_model.id)

        put "/admin/plugins/discourse-ai/ai-agents/#{agent.id}.json",
            params: {
              ai_agent: {
                field => true,
              },
            }

        expect(response).to have_http_status(:ok)
        agent.reload
        expect(agent.user).to be_present
        expect(response.parsed_body.dig("ai_agent", "user", "id")).to eq(agent.user_id)
      end
    end

    it "creates a missing bot user for a personal-message agent" do
      SiteSetting.ai_bot_enabled = true
      agent =
        Fabricate(
          :ai_agent,
          name: "personal_only_bot",
          user_id: nil,
          allow_personal_messages: false,
        )

      put "/admin/plugins/discourse-ai/ai-agents/#{agent.id}.json",
          params: {
            ai_agent: {
              allow_personal_messages: true,
            },
          }

      expect(response).to have_http_status(:ok)
      expect(agent.reload.user).to be_present
      expect(response.parsed_body.dig("ai_agent", "user", "id")).to eq(agent.user_id)
    end

    it "allows us to trivially clear top_p and temperature" do
      agent = Fabricate(:ai_agent, name: "test_bot2", top_p: 0.5, temperature: 0.1)
      put "/admin/plugins/discourse-ai/ai-agents/#{agent.id}.json",
          params: {
            ai_agent: {
              top_p: "",
              temperature: "",
            },
          }

      expect(response).to have_http_status(:ok)
      agent.reload

      expect(agent.top_p).to eq(nil)
      expect(agent.temperature).to eq(nil)
    end

    it "logs staff action when updating a agent" do
      agent = Fabricate(:ai_agent, name: "original_name", description: "original description")

      # Update the agent
      put "/admin/plugins/discourse-ai/ai-agents/#{agent.id}.json",
          params: {
            ai_agent: {
              name: "updated_name",
              description: "updated description",
            },
          }

      expect(response).to have_http_status(:ok)
      agent.reload
      expect(agent.name).to eq("updated_name")
      expect(agent.description).to eq("updated description")

      # Now verify the log was created with the right subject
      history =
        UserHistory.where(
          action: UserHistory.actions[:custom_staff],
          custom_type: "update_ai_agent",
        ).last
      expect(history).to be_present
      expect(history.subject).to eq("updated_name") # Verify subject is set to the new name
    end

    it "supports updating rag params" do
      agent = Fabricate(:ai_agent, name: "test_bot2")

      put "/admin/plugins/discourse-ai/ai-agents/#{agent.id}.json",
          params: {
            ai_agent: {
              rag_chunk_tokens: "102",
              rag_chunk_overlap_tokens: "12",
              rag_conversation_chunks: "13",
              rag_llm_model_id: llm_model.id,
            },
          }

      expect(response).to have_http_status(:ok)
      agent.reload

      expect(agent.rag_chunk_tokens).to eq(102)
      expect(agent.rag_chunk_overlap_tokens).to eq(12)
      expect(agent.rag_conversation_chunks).to eq(13)
      expect(agent.rag_llm_model_id).to eq(llm_model.id)
    end

    it "supports creating, updating, and removing URL-backed RAG sources" do
      agent = Fabricate(:ai_agent, name: "url_source_bot")

      put "/admin/plugins/discourse-ai/ai-agents/#{agent.id}.json",
          params: {
            ai_agent: {
              rag_document_sources_attributes: [
                { url: "https://example.com/docs", refresh_interval_hours: 12 },
              ],
            },
          }

      expect(response).to have_http_status(:ok)
      source = agent.rag_document_sources.find_by!(url: "https://example.com/docs")
      expect(response.parsed_body.dig("ai_agent", "rag_document_sources", 0)).to include(
        "id" => source.id,
        "url" => source.url,
        "refresh_interval_hours" => 12,
      )

      source_upload = Fabricate(:upload)
      source.update_columns(upload_id: source_upload.id)
      UploadReference.ensure_exist!(target: agent, upload_ids: [source_upload.id])

      put "/admin/plugins/discourse-ai/ai-agents/#{agent.id}.json",
          params: {
            ai_agent: {
              rag_uploads: [],
              rag_document_sources_attributes: [
                { id: source.id, url: source.url, refresh_interval_hours: 48 },
              ],
            },
          }

      expect(response).to have_http_status(:ok)
      expect(source.reload.refresh_interval_hours).to eq(48)
      expect(UploadReference.exists?(target: agent, upload_id: source_upload.id)).to eq(true)
      expect(response.parsed_body.dig("ai_agent", "rag_uploads")).to eq([])

      put "/admin/plugins/discourse-ai/ai-agents/#{agent.id}.json",
          params: {
            ai_agent: {
              rag_document_sources_attributes: [{ id: source.id, _destroy: true }],
            },
          }

      expect(response).to have_http_status(:ok)
      expect(RagDocumentSource.exists?(source.id)).to eq(false)
    end

    it "supports updating token budget params" do
      agent = Fabricate(:ai_agent, name: "test_bot2")

      put "/admin/plugins/discourse-ai/ai-agents/#{agent.id}.json",
          params: {
            ai_agent: {
              max_turn_tokens: 8000,
              compression_threshold: 75,
            },
          }

      expect(response).to have_http_status(:ok)
      agent.reload

      expect(agent.max_turn_tokens).to eq(8000)

      expect(agent.compression_threshold).to eq(75)
    end

    it "supports updating selected MCP tool names" do
      server = Fabricate(:ai_mcp_server, name: "Jira")
      agent = Fabricate(:ai_agent, name: "test_bot2")
      agent.ai_mcp_servers << server
      DiscourseAi::Mcp::ToolRegistry
        .stubs(:tool_definitions_for)
        .with(server)
        .returns(
          [{ "name" => "search_issues", "description" => "Search issues", "inputSchema" => {} }],
        )

      put "/admin/plugins/discourse-ai/ai-agents/#{agent.id}.json",
          params: {
            ai_agent: {
              mcp_server_ids: [server.id],
              mcp_server_tool_names: {
                server.id.to_s => ["search_issues"],
              },
            },
          }

      expect(response).to have_http_status(:ok)
      expect(agent.reload.ai_agent_mcp_servers.first.selected_tool_names).to eq(["search_issues"])
    end

    it "preserves hidden disabled MCP assignments when updating visible ones" do
      enabled_server = Fabricate(:ai_mcp_server, name: "Jira")
      disabled_server = Fabricate(:ai_mcp_server, name: "Legacy Docs", enabled: false)
      agent = Fabricate(:ai_agent, name: "test_bot2")
      agent.ai_mcp_servers << enabled_server
      agent.ai_mcp_servers << disabled_server
      DiscourseAi::Mcp::ToolRegistry
        .stubs(:tool_definitions_for)
        .with(enabled_server)
        .returns(
          [{ "name" => "search_issues", "description" => "Search issues", "inputSchema" => {} }],
        )
      agent
        .ai_agent_mcp_servers
        .find_by!(ai_mcp_server_id: disabled_server.id)
        .update!(selected_tool_names: ["search_legacy"])

      put "/admin/plugins/discourse-ai/ai-agents/#{agent.id}.json",
          params: {
            ai_agent: {
              name: "updated",
              mcp_server_ids: [enabled_server.id],
              mcp_server_tool_names: {
                enabled_server.id.to_s => ["search_issues"],
              },
            },
          }

      expect(response).to have_http_status(:ok)

      agent.reload
      expect(agent.ai_mcp_servers.pluck(:id)).to contain_exactly(
        enabled_server.id,
        disabled_server.id,
      )
      expect(
        agent
          .ai_agent_mcp_servers
          .find_by!(ai_mcp_server_id: disabled_server.id)
          .selected_tool_names,
      ).to eq(["search_legacy"])
    end

    it "supports updating vision params" do
      agent = Fabricate(:ai_agent, name: "test_bot2")
      put "/admin/plugins/discourse-ai/ai-agents/#{agent.id}.json",
          params: {
            ai_agent: {
              vision_enabled: true,
              vision_max_pixels: 512 * 512,
            },
          }

      expect(response).to have_http_status(:ok)
      agent.reload

      expect(agent.vision_enabled).to eq(true)
      expect(agent.vision_max_pixels).to eq(512 * 512)
    end

    it "does not allow temperature and top p changes on stock agents" do
      put "/admin/plugins/discourse-ai/ai-agents/#{DiscourseAi::Agents::Agent.system_agents.values.first}.json",
          params: {
            ai_agent: {
              top_p: 0.5,
              temperature: 0.1,
            },
          }

      expect(response).to have_http_status(:unprocessable_entity)
    end

    context "with valid params" do
      it "updates the requested ai_agent" do
        put "/admin/plugins/discourse-ai/ai-agents/#{ai_agent.id}.json",
            params: {
              ai_agent: {
                name: "SuperBot",
                enabled: false,
                tools: ["search"],
              },
            }

        expect(response).to have_http_status(:ok)
        expect(response.content_type).to include("application/json")

        ai_agent.reload
        expect(ai_agent.name).to eq("SuperBot")
        expect(ai_agent.enabled).to eq(false)
        expect(ai_agent.tools).to eq([["search", nil, false]])
      end
    end

    it "strictly parses, normalizes, and persists subagent IDs" do
      first_child = Fabricate(:ai_agent)
      second_child = Fabricate(:ai_agent)

      put "/admin/plugins/discourse-ai/ai-agents/#{ai_agent.id}.json",
          params: {
            ai_agent: {
              subagent_ids: [second_child.id.to_s, first_child.id, second_child.id],
            },
          }

      expect(response).to have_http_status(:ok)
      expect(ai_agent.reload.subagent_ids).to eq([second_child.id, first_child.id])
    end

    it "logs subagent allowlist changes with before and after IDs" do
      first_child = Fabricate(:ai_agent)
      second_child = Fabricate(:ai_agent)
      ai_agent.update!(subagent_ids: [first_child.id])

      put "/admin/plugins/discourse-ai/ai-agents/#{ai_agent.id}.json",
          params: {
            ai_agent: {
              subagent_ids: [second_child.id],
            },
          }

      expect(response).to have_http_status(:ok)
      history =
        UserHistory.where(
          action: UserHistory.actions[:custom_staff],
          custom_type: "update_ai_agent",
        ).last
      expect(history.details).to include("subagent_ids: [#{first_child.id}] → [#{second_child.id}]")
    end

    it "rejects malformed subagent IDs without changing the agent" do
      original_name = ai_agent.name

      put "/admin/plugins/discourse-ai/ai-agents/#{ai_agent.id}.json",
          params: {
            ai_agent: {
              name: "changed",
              subagent_ids: ["12x"],
            },
          }

      expect(response).to have_http_status(:unprocessable_entity)
      expect(ai_agent.reload.name).to eq(original_name)
    end

    context "with system agents" do
      it "does not allow editing of system prompts" do
        put "/admin/plugins/discourse-ai/ai-agents/#{DiscourseAi::Agents::Agent.system_agents.values.first}.json",
            params: {
              ai_agent: {
                system_prompt: "you are not a helpful bot",
              },
            }

        expect(response).to have_http_status(:unprocessable_entity)
        expect(response.parsed_body["errors"].join).not_to be_blank
        expect(response.parsed_body["errors"].join).not_to include("en.discourse")
      end

      it "does not allow editing of tools" do
        put "/admin/plugins/discourse-ai/ai-agents/#{DiscourseAi::Agents::Agent.system_agents.values.first}.json",
            params: {
              ai_agent: {
                tools: %w[SearchCommand ImageCommand],
              },
            }

        expect(response).to have_http_status(:unprocessable_entity)
        expect(response.parsed_body["errors"].join).not_to be_blank
        expect(response.parsed_body["errors"].join).not_to include("en.discourse")
      end

      it "does not allow editing of name and description cause it is localized" do
        put "/admin/plugins/discourse-ai/ai-agents/#{DiscourseAi::Agents::Agent.system_agents.values.first}.json",
            params: {
              ai_agent: {
                name: "bob",
                description: "the bob",
              },
            }

        expect(response).to have_http_status(:unprocessable_entity)
        expect(response.parsed_body["errors"].join).not_to be_blank
        expect(response.parsed_body["errors"].join).not_to include("en.discourse")
      end

      it "allows editing thinking effort and refreshes the cached agent class" do
        agent_id = DiscourseAi::Agents::Agent.system_agents.values.first
        cached_agent = AiAgent.all_agents(enabled_only: false).find { |agent| agent.id == agent_id }
        expect(cached_agent.thinking_effort).not_to eq("high")

        put "/admin/plugins/discourse-ai/ai-agents/#{agent_id}.json",
            params: {
              ai_agent: {
                thinking_effort: "high",
              },
            }

        expect(response).to be_successful
        expect(AiAgent.find(agent_id).thinking_effort).to eq("high")

        cached_agent = AiAgent.all_agents(enabled_only: false).find { |agent| agent.id == agent_id }
        expect(cached_agent.thinking_effort).to eq("high")
      end

      it "does allow some actions" do
        put "/admin/plugins/discourse-ai/ai-agents/#{DiscourseAi::Agents::Agent.system_agents.values.first}.json",
            params: {
              ai_agent: {
                allowed_group_ids: [Group::AUTO_GROUPS[:trust_level_1]],
                enabled: false,
                priority: 989,
              },
            }

        expect(response).to be_successful
      end
    end

    context "with invalid params" do
      it "renders a JSON response with errors for the ai_agent" do
        put "/admin/plugins/discourse-ai/ai-agents/#{ai_agent.id}.json",
            params: {
              ai_agent: {
                name: "",
              },
            } # invalid attribute
        expect(response).to have_http_status(:unprocessable_entity)
        expect(response.content_type).to include("application/json")
      end
    end
  end

  describe "DELETE #destroy with a parent agent" do
    it "removes the deleted agent from parent subagent IDs" do
      child = Fabricate(:ai_agent)
      parent = Fabricate(:ai_agent, subagent_ids: [child.id])

      delete "/admin/plugins/discourse-ai/ai-agents/#{child.id}.json"

      expect(response).to have_http_status(:no_content)
      expect(parent.reload.subagent_ids).to eq([])
    end
  end

  describe "GET #export" do
    fab!(:ai_tool) do
      AiTool.create!(
        name: "Test Tool",
        tool_name: "test_tool",
        description: "A test tool",
        script: "function invoke(params) { return 'test'; }",
        parameters: [{ name: "query", type: "string", required: true }],
        summary: "Test tool summary",
        created_by_id: admin.id,
      )
    end

    fab!(:agent_with_tools) do
      AiAgent.create!(
        name: "ToolMaster",
        description: "A agent with custom tools",
        system_prompt: "You are a tool master",
        tools: [
          ["SearchCommand", { "base_query" => "test" }, true],
          ["custom-#{ai_tool.id}", { "max_results" => 10 }, false],
        ],
        temperature: 0.8,
        top_p: 0.9,
        thinking_effort: "high",
        response_format: [{ type: "string", key: "summary" }],
        examples: [["user example", "assistant example"]],
        default_llm_id: llm_model.id,
      )
    end

    # parity: plugin-ai.agents.export
    it "exports a agent as JSON" do
      get "/admin/plugins/discourse-ai/ai-agents/#{agent_with_tools.id}/export.json"

      expect(response).to be_successful
      expect(response.headers["Content-Disposition"]).to include("attachment")
      expect(response.headers["Content-Disposition"]).to include("toolmaster.json")

      json = response.parsed_body
      expect(json["meta"]["version"]).to eq("1.0")
      expect(json["meta"]["exported_at"]).to be_present

      agent_data = json["agent"]
      expect(agent_data["name"]).to eq("ToolMaster")
      expect(agent_data["description"]).to eq("A agent with custom tools")
      expect(agent_data["system_prompt"]).to eq("You are a tool master")
      expect(agent_data["temperature"]).to eq(0.8)
      expect(agent_data["top_p"]).to eq(0.9)
      expect(agent_data["thinking_effort"]).to eq("high")
      expect(agent_data["response_format"]).to eq([{ "type" => "string", "key" => "summary" }])
      expect(agent_data["examples"]).to eq([["user example", "assistant example"]])

      # Check that custom tool ID is replaced with tool_name
      expect(agent_data["tools"]).to include(
        ["SearchCommand", { "base_query" => "test" }, true],
        ["custom-test_tool", { "max_results" => 10 }, false],
      )

      # Check custom tools are exported
      expect(json["custom_tools"]).to be_an(Array)
      expect(json["custom_tools"].length).to eq(1)

      custom_tool = json["custom_tools"].first
      expect(custom_tool["identifier"]).to eq("test_tool")
      expect(custom_tool["name"]).to eq("Test Tool")
      expect(custom_tool["description"]).to eq("A test tool")
      expect(custom_tool["script"]).to eq("function invoke(params) { return 'test'; }")
      expect(custom_tool["parameters"]).to eq(
        [{ "name" => "query", "type" => "string", "required" => true }],
      )
    end

    it "exports subagent names in selection order instead of database IDs" do
      first_child = Fabricate(:ai_agent, name: "Zebra")
      second_child = Fabricate(:ai_agent, name: "Alpha")
      agent_with_tools.update!(subagent_ids: [first_child.id, second_child.id])

      get "/admin/plugins/discourse-ai/ai-agents/#{agent_with_tools.id}/export.json"

      expect(response.parsed_body.dig("agent", "subagents")).to eq(%w[Zebra Alpha])
    end

    it "handles agents without custom tools" do
      agent = Fabricate(:ai_agent, tools: ["SearchCommand"])

      get "/admin/plugins/discourse-ai/ai-agents/#{agent.id}/export.json"

      expect(response).to be_successful
      json = response.parsed_body
      expect(json["custom_tools"]).to eq([])
      expect(json["agent"]["tools"]).to eq(["SearchCommand"])
    end

    it "returns 404 for non-existent agent" do
      get "/admin/plugins/discourse-ai/ai-agents/999999/export.json"
      expect(response).to have_http_status(:not_found)
    end
  end

  describe "POST #import" do
    let(:valid_import_data) do
      {
        meta: {
          version: "1.0",
          exported_at: Time.zone.now.iso8601,
        },
        agent: {
          name: "ImportedAgent",
          description: "An imported agent",
          system_prompt: "You are an imported assistant",
          temperature: 0.7,
          top_p: 0.8,
          thinking_effort: "medium",
          response_format: [{ type: "string", key: "answer" }],
          examples: [["hello", "hi there"]],
          tools: ["SearchCommand", ["ReadCommand", { max_length: 1000 }, true]],
        },
        custom_tools: [],
      }
    end

    # parity: plugin-ai.agents.import
    it "imports a conversational agent without a user when the bot is disabled" do
      SiteSetting.ai_bot_enabled = false

      expect {
        post "/admin/plugins/discourse-ai/ai-agents/import.json",
             params: valid_import_data,
             as: :json
      }.not_to change(User, :count)

      expect(response).to have_http_status(:created)
      agent = AiAgent.find(response.parsed_body.dig("ai_agent", "id"))
      expect(agent.allow_personal_messages).to eq(true)
      expect(agent.user).to be_nil
    end

    it "provisions a user when importing a conversational agent with the bot enabled" do
      SiteSetting.ai_bot_enabled = true

      expect {
        post "/admin/plugins/discourse-ai/ai-agents/import.json",
             params: valid_import_data,
             as: :json
      }.to change(User, :count).by(1)

      expect(response).to have_http_status(:created)
      agent = AiAgent.find(response.parsed_body.dig("ai_agent", "id"))
      expect(agent.allow_personal_messages).to eq(true)
      expect(agent.user).to be_present
    end

    it "does not overwrite an external agent even when forced" do
      bot = Fabricate(:bot, interactive_bot: true)
      agent =
        Fabricate(:ai_agent, external_bot: true, user: bot, name: valid_import_data[:agent][:name])

      expect do
        post "/admin/plugins/discourse-ai/ai-agents/import.json",
             params: valid_import_data.merge(force: true),
             as: :json
      end.not_to change { agent.reload.attributes }

      expect(response).to have_http_status(:unprocessable_entity)
    end

    it "imports a new agent successfully without external engine settings" do
      valid_import_data[:agent].merge!(external_bot: true, title_llm_model_id: llm_model.id)
      expect {
        post "/admin/plugins/discourse-ai/ai-agents/import.json",
             params: valid_import_data,
             as: :json
        expect(response).to have_http_status(:created)
      }.to change(AiAgent, :count).by(1)

      agent = AiAgent.find_by(name: "ImportedAgent")
      expect(agent).to have_attributes(external_bot: false, title_llm_model_id: nil)
      expect(agent.description).to eq("An imported agent")
      expect(agent.system_prompt).to eq("You are an imported assistant")
      expect(agent.temperature).to eq(0.7)
      expect(agent.top_p).to eq(0.8)
      expect(agent.thinking_effort).to eq("medium")
      expect(agent.response_format).to eq([{ "type" => "string", "key" => "answer" }])
      expect(agent.examples).to eq([["hello", "hi there"]])
      expect(agent.tools).to eq(["SearchCommand", ["ReadCommand", { "max_length" => 1000 }, true]])
    end

    it "imports a agent with custom tools" do
      import_data_with_tools = valid_import_data.deep_dup
      import_data_with_tools[:agent][:tools] = [
        "SearchCommand",
        ["custom-my_custom_tool", { param1: "value1" }, false],
      ]
      import_data_with_tools[:custom_tools] = [
        {
          identifier: "my_custom_tool",
          name: "My Custom Tool",
          description: "A custom tool for testing",
          tool_name: "my_custom_tool",
          parameters: [{ name: "param1", type: "string", required: true }],
          summary: "Custom tool summary",
          script: "function invoke(params) { return params.param1; }",
        },
      ]

      expect {
        post "/admin/plugins/discourse-ai/ai-agents/import.json",
             params: import_data_with_tools,
             as: :json
      }.to change(AiAgent, :count).by(1).and change(AiTool, :count).by(1)

      expect(response).to have_http_status(:created)

      agent = AiAgent.find_by(name: "ImportedAgent")
      expect(agent).to be_present

      tool = AiTool.find_by(tool_name: "my_custom_tool")
      expect(tool).to be_present
      expect(tool.name).to eq("My Custom Tool")
      expect(tool.description).to eq("A custom tool for testing")
      expect(tool.script).to eq("function invoke(params) { return params.param1; }")

      # Check that the tool reference uses the ID
      expect(agent.tools).to include(
        "SearchCommand",
        ["custom-#{tool.id}", { "param1" => "value1" }, false],
      )
    end

    it "imports subagents by name" do
      child = Fabricate(:ai_agent, name: "Imported Child")
      import_data = valid_import_data.deep_dup
      import_data[:agent][:subagents] = [child.name]

      post "/admin/plugins/discourse-ai/ai-agents/import.json", params: import_data, as: :json

      expect(response).to have_http_status(:created)
      expect(AiAgent.find_by!(name: "ImportedAgent").subagent_ids).to eq([child.id])
    end

    it "returns structured conflicts for missing imported subagents" do
      import_data = valid_import_data.deep_dup
      import_data[:agent][:subagents] = ["Missing fact checker"]

      post "/admin/plugins/discourse-ai/ai-agents/import.json", params: import_data, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body["conflicts"]["subagents"]).to eq(["Missing fact checker"])
    end

    it "prevents importing duplicate agents by default" do
      _existing_agent = Fabricate(:ai_agent, name: "ImportedAgent")

      post "/admin/plugins/discourse-ai/ai-agents/import.json", params: valid_import_data, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body["errors"].join).to include("ImportedAgent")
    end

    it "allows overwriting existing agents with force=true" do
      existing_agent = Fabricate(:ai_agent, name: "ImportedAgent", description: "Old description")

      import_data = valid_import_data.merge(force: true)

      expect {
        post "/admin/plugins/discourse-ai/ai-agents/import.json", params: import_data, as: :json
      }.not_to change(AiAgent, :count)

      expect(response).to have_http_status(:ok)

      existing_agent.reload
      expect(existing_agent.description).to eq("An imported agent")
      expect(existing_agent.system_prompt).to eq("You are an imported assistant")
    end

    it "overwrites existing custom tools with force=true when importing a new agent" do
      existing_tool =
        Fabricate(
          :ai_tool,
          name: "Old Community Scanner",
          tool_name: "scan_public_discourse_community",
          description: "Old description",
          parameters: [],
          summary: "Old summary",
          script: "function invoke() { return 'old'; }",
        )

      import_data_with_tools = valid_import_data.deep_dup.merge(force: true)
      import_data_with_tools[:agent][:tools] = [
        ["custom-scan_public_discourse_community", { max_results: 20 }, false],
      ]
      import_data_with_tools[:custom_tools] = [
        {
          identifier: "scan_public_discourse_community",
          name: "Community Scanner",
          description: "Scans the public Discourse community",
          tool_name: "scan_public_discourse_community",
          parameters: [{ name: "max_results", type: "integer", required: false }],
          summary: "Returns matching public community topics",
          script: "function invoke(params) { return params.max_results || 10; }",
        },
      ]

      initial_tool_count = AiTool.count

      expect {
        post "/admin/plugins/discourse-ai/ai-agents/import.json",
             params: import_data_with_tools,
             as: :json
      }.to change(AiAgent, :count).by(1)

      expect(response).to have_http_status(:created)
      expect(AiTool.count).to eq(initial_tool_count)

      agent = AiAgent.find_by(name: "ImportedAgent")
      expect(agent).to be_present

      existing_tool.reload
      expect(existing_tool.name).to eq("Community Scanner")
      expect(existing_tool.description).to eq("Scans the public Discourse community")
      expect(existing_tool.summary).to eq("Returns matching public community topics")
      expect(existing_tool.script).to eq(
        "function invoke(params) { return params.max_results || 10; }",
      )

      expect(agent.tools).to eq([["custom-#{existing_tool.id}", { "max_results" => 20 }, false]])
    end

    it "handles invalid import data gracefully" do
      invalid_data = { invalid: "data" }

      post "/admin/plugins/discourse-ai/ai-agents/import.json", params: invalid_data, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body["errors"]).to be_present
    end

    it "handles missing agent data" do
      invalid_data = { meta: { version: "1.0" } }

      post "/admin/plugins/discourse-ai/ai-agents/import.json", params: invalid_data, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
    end

    context "with legacy persona format" do
      let(:legacy_import_data) do
        {
          meta: {
            version: "1.0",
            exported_at: Time.zone.now.iso8601,
          },
          persona: {
            name: "LegacyPersona",
            description: "A legacy persona import",
            system_prompt: "You are a legacy assistant",
            temperature: 0.5,
            top_p: 0.9,
            response_format: [],
            examples: [],
            tools: ["SearchCommand"],
          },
          custom_tools: [],
        }
      end

      it "imports a legacy persona payload" do
        expect {
          post "/admin/plugins/discourse-ai/ai-agents/import.json",
               params: legacy_import_data,
               as: :json
          expect(response).to have_http_status(:created)
        }.to change(AiAgent, :count).by(1)

        agent = AiAgent.find_by(name: "LegacyPersona")
        expect(agent).to be_present
        expect(agent.description).to eq("A legacy persona import")
      end

      it "detects conflicts with legacy persona payload" do
        Fabricate(:ai_agent, name: "LegacyPersona")

        post "/admin/plugins/discourse-ai/ai-agents/import.json",
             params: legacy_import_data,
             as: :json

        expect(response).to have_http_status(:unprocessable_entity)
        expect(response.parsed_body["errors"].join).to include("LegacyPersona")
      end

      it "overwrites with force=true on legacy persona payload" do
        existing = Fabricate(:ai_agent, name: "LegacyPersona", description: "Old")

        post "/admin/plugins/discourse-ai/ai-agents/import.json",
             params: legacy_import_data.merge(force: true),
             as: :json

        expect(response).to have_http_status(:ok)
        existing.reload
        expect(existing.description).to eq("A legacy persona import")
      end
    end

    it "logs staff action when importing a new agent" do
      post "/admin/plugins/discourse-ai/ai-agents/import.json", params: valid_import_data, as: :json

      expect(response).to have_http_status(:created)

      history =
        UserHistory.where(
          action: UserHistory.actions[:custom_staff],
          custom_type: "create_ai_agent",
        ).last
      expect(history).to be_present
      expect(history.subject).to eq("ImportedAgent")
    end

    it "logs staff action when updating an existing agent" do
      _existing_agent = Fabricate(:ai_agent, name: "ImportedAgent")

      import_data = valid_import_data.merge(force: true)

      post "/admin/plugins/discourse-ai/ai-agents/import.json", params: import_data, as: :json

      expect(response).to have_http_status(:ok)

      history =
        UserHistory.where(
          action: UserHistory.actions[:custom_staff],
          custom_type: "update_ai_agent",
        ).last
      expect(history).to be_present
      expect(history.subject).to eq("ImportedAgent")
    end
  end

  describe "DELETE #destroy" do
    it "destroys the requested ai_agent" do
      expect {
        delete "/admin/plugins/discourse-ai/ai-agents/#{ai_agent.id}.json"

        expect(response).to have_http_status(:no_content)
      }.to change(AiAgent, :count).by(-1)
    end

    # parity: plugin-ai.agents.delete
    it "logs staff action when deleting a agent" do
      # Capture agent details before deletion
      _agent_id = ai_agent.id
      agent_name = ai_agent.name

      # Delete the agent
      delete "/admin/plugins/discourse-ai/ai-agents/#{ai_agent.id}.json"
      expect(response).to have_http_status(:no_content)

      # Now verify the log was created with the right subject
      history =
        UserHistory.where(
          action: UserHistory.actions[:custom_staff],
          custom_type: "delete_ai_agent",
        ).last
      expect(history).to be_present
      expect(history.subject).to eq(agent_name) # Verify subject is set to name
    end

    it "is not allowed to delete system agents" do
      expect {
        delete "/admin/plugins/discourse-ai/ai-agents/#{DiscourseAi::Agents::Agent.system_agents.values.first}.json"
        expect(response).to have_http_status(:unprocessable_entity)
        expect(response.parsed_body["errors"].join).not_to be_blank
        # let's make sure this is translated
        expect(response.parsed_body["errors"].join).not_to include("en.discourse")
      }.not_to change(AiAgent, :count)
    end
  end

  describe "#stream_reply" do
    fab!(:llm) { Fabricate(:llm_model, name: "fake_llm", provider: "fake") }
    let(:fake_endpoint) { DiscourseAi::Completions::Endpoints::Fake }

    before { fake_endpoint.delays = [] }

    after { fake_endpoint.reset! }

    it "ensures agent exists" do
      post "/admin/plugins/discourse-ai/ai-agents/stream-reply.json"
      expect(response).to have_http_status(:unprocessable_entity)
      # this ensures localization key is actually in the yaml
      expect(response.body).to include("agent_name")
    end

    it "ensures question exists" do
      ai_agent.update!(default_llm_id: llm.id)

      post "/admin/plugins/discourse-ai/ai-agents/stream-reply.json",
           params: {
             agent_id: ai_agent.id,
             user_unique_id: "site:test.com:user_id:1",
           }
      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.body).to include("query")
    end

    it "ensure agent has a user specified" do
      ai_agent.update!(default_llm_id: llm.id)

      post "/admin/plugins/discourse-ai/ai-agents/stream-reply.json",
           params: {
             agent_id: ai_agent.id,
             query: "how are you today?",
             user_unique_id: "site:test.com:user_id:1",
           }

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.body).to include("associated")
    end

    def parse_streamed_response(raw_http)
      lines = raw_http.split("\r\n")

      header_lines, _, payload_lines = lines.chunk { |l| l == "" }.map(&:last)

      preamble = <<~PREAMBLE.strip
        HTTP/1.1 200 OK
        Content-Type: text/plain; charset=utf-8
        Transfer-Encoding: chunked
        Cache-Control: no-cache, no-store, must-revalidate
        Connection: close
        X-Accel-Buffering: no
        X-Content-Type-Options: nosniff
      PREAMBLE

      expect(header_lines.join("\n")).to eq(preamble)

      parsed = +""
      chunks = []
      context_info = nil

      payload_lines.each_slice(2) do |size, data|
        size = size.to_i(16)
        data = data.to_s
        expect(data.bytesize).to eq(size)

        if size > 0
          json = JSON.parse(data)
          chunks << json
          parsed << json["partial"].to_s

          context_info = json if json["topic_id"]
        end
      end

      { parsed: parsed, context_info: context_info, chunks: chunks }
    end

    def validate_streamed_response(raw_http, expected)
      response = parse_streamed_response(raw_http)
      expect(response[:parsed]).to eq(expected)
      response[:context_info]
    end

    it "is able to create a new conversation" do
      Jobs.run_immediately!
      # trust level 0
      SiteSetting.ai_bot_allowed_groups = "10"

      SiteSetting.ai_default_llm_model = llm.id
      fake_endpoint.fake_content = ["This is a test! Testing!", "An amazing title"]

      ai_agent.create_user!
      ai_agent.update!(
        allowed_group_ids: [Group::AUTO_GROUPS[:trust_level_0]],
        default_llm: nil,
        allow_personal_messages: true,
        system_prompt: "you are a helpful bot",
      )

      io_out, io_in = IO.pipe

      post "/admin/plugins/discourse-ai/ai-agents/stream-reply.json",
           params: {
             agent_name: ai_agent.name,
             query: "how are you today?",
             user_unique_id: "site:test.com:user_id:1",
             preferred_username: "test_user",
             custom_instructions: "To be appended to system prompt",
           },
           env: {
             "rack.hijack" => lambda { io_in },
           }

      # this is a fake response but it catches errors
      expect(response).to have_http_status(:no_content)

      raw = io_out.read
      context_info = validate_streamed_response(raw, "This is a test! Testing!")

      system_prompt = fake_endpoint.previous_calls[-2][:dialect].prompt.messages.first[:content]

      expect(system_prompt).to eq("you are a helpful bot\nTo be appended to system prompt")

      expect(context_info["topic_id"]).to be_present
      topic = Topic.find(context_info["topic_id"])
      last_post = topic.posts.order(:created_at).last
      expect(last_post.raw).to eq("This is a test! Testing!")

      user_post = topic.posts.find_by(post_number: 1)
      expect(user_post.raw).to eq("how are you today?")

      # need ai agent and user
      expect(topic.topic_allowed_users.count).to eq(2)
      expect(topic.archetype).to eq(Archetype.private_message)
      expect(topic.title).to eq("An amazing title")
      expect(topic.posts.count).to eq(2)

      tool_call =
        DiscourseAi::Completions::ToolCall.new(
          name: "discourse_category_list",
          parameters: {
          },
          id: "tool_1",
        )

      fake_endpoint.fake_content = [tool_call, "this is the response after the tool"]
      # this simplifies function calls
      fake_endpoint.chunk_count = 1

      ai_agent.update!(tools: ["Categories"], show_thinking: true)

      # lets also unstage the user and add the user to tl0
      # this will ensure there are no feedback loops
      new_user = user_post.user
      new_user.update!(staged: false)
      Group.user_trust_level_change!(new_user.id, new_user.trust_level)

      # double check this happened and user is in group
      agents = AiAgent.allowed_modalities(user: new_user.reload, allow_personal_messages: true)
      expect(agents.map { |agent| agent[:id] }).to include(ai_agent.id)

      io_out, io_in = IO.pipe

      post "/admin/plugins/discourse-ai/ai-agents/stream-reply.json",
           params: {
             agent_id: ai_agent.id,
             query: "how are you now?",
             user_unique_id: "site:test.com:user_id:1",
             preferred_username: "test_user",
             topic_id: context_info["topic_id"],
           },
           env: {
             "rack.hijack" => lambda { io_in },
           }

      # this is a fake response but it catches errors
      expect(response).to have_http_status(:no_content)

      raw = io_out.read
      context_info = validate_streamed_response(raw, "this is the response after the tool")

      topic = topic.reload
      last_post = topic.posts.order(:created_at).last

      expect(last_post.raw).to end_with("this is the response after the tool")
      # function call is visible in the post
      expect(last_post.raw[0..8]).to eq("<details ")
      expect(last_post.raw).to include("ai-thinking")

      user_post = topic.posts.find_by(post_number: 3)
      expect(user_post.raw).to eq("how are you now?")
      expect(user_post.user.username).to eq("test_user")
      expect(user_post.user.custom_fields).to eq(
        { "ai-stream-conversation-unique-id" => "site:test.com:user_id:1" },
      )

      expect(topic.posts.count).to eq(4)
    end

    it "supports custom injected tools with resume tokens" do
      Jobs.run_immediately!
      SiteSetting.ai_bot_allowed_groups = "10"

      ai_agent.create_user!
      ai_agent.update!(
        allowed_group_ids: [Group::AUTO_GROUPS[:trust_level_0]],
        default_llm_id: llm.id,
        allow_personal_messages: true,
        system_prompt: "you are a helpful bot",
      )

      fake_endpoint.fake_content = [
        DiscourseAi::Completions::ToolCall.new(
          name: "client_weather",
          parameters: {
            city: "Austin",
          },
          id: "tool_1",
        ),
        "This is the response after a client tool call.",
        "Tool flow title",
      ]
      fake_endpoint.chunk_count = 1

      io_out, io_in = IO.pipe

      post "/admin/plugins/discourse-ai/ai-agents/stream-reply.json",
           params: {
             agent_id: ai_agent.id,
             query: "What's the weather?",
             user_unique_id: "site:test.com:user_id:42",
             preferred_username: "tool_user",
             custom_tools: [
               {
                 name: "client_weather",
                 description: "Gets weather from the client runtime",
                 parameters: [
                   {
                     name: "city",
                     description: "City to fetch weather for",
                     type: "string",
                     required: true,
                   },
                 ],
               },
             ],
           },
           env: {
             "rack.hijack" => lambda { io_in },
           }

      expect(response).to have_http_status(:no_content)

      parsed = parse_streamed_response(io_out.read)
      context = parsed[:context_info]
      tool_event = parsed[:chunks].find { |chunk| chunk["event"] == "tool_calls" }

      expect(parsed[:parsed]).to eq("")
      expect(context["topic_id"]).to be_present
      expect(tool_event).to be_present
      expect(tool_event.dig("tool_calls", 0, "name")).to eq("client_weather")
      expect(tool_event["resume_token"]).to be_present

      topic = Topic.find(context["topic_id"])
      expect(topic.posts.count).to eq(1)
      expect(topic.posts.first.raw).to eq("What's the weather?")

      io_out, io_in = IO.pipe

      post "/admin/plugins/discourse-ai/ai-agents/stream-reply.json",
           params: {
             resume_token: tool_event["resume_token"],
             tool_results: [{ tool_call_id: "tool_1", content: { temperature_c: 23 } }],
           },
           env: {
             "rack.hijack" => lambda { io_in },
           }

      expect(response).to have_http_status(:no_content)

      resumed = parse_streamed_response(io_out.read)
      expect(resumed[:parsed]).to eq("This is the response after a client tool call.")

      topic.reload
      expect(topic.posts.count).to eq(2)
      expect(topic.posts.order(:created_at).last.raw).to eq(
        "This is the response after a client tool call.",
      )
      expect(topic.title).to eq("Tool flow title")
    end

    it "validates resume requests include tool_results" do
      resume_token = SecureRandom.hex(12)
      Discourse.redis.setex(
        DiscourseAi::AiBot::StreamReplyCustomToolsSession.redis_key(resume_token),
        60,
        { prompt: { messages: [], tools: [] } }.to_json,
      )

      post "/admin/plugins/discourse-ai/ai-agents/stream-reply.json",
           params: {
             resume_token: resume_token,
           }

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body["errors"].join).to include("tool_results")
    end

    it "supports parallel tool calls in one completion turn" do
      Jobs.run_immediately!
      SiteSetting.ai_bot_allowed_groups = "10"

      ai_agent.create_user!
      ai_agent.update!(
        allowed_group_ids: [Group::AUTO_GROUPS[:trust_level_0]],
        default_llm_id: llm.id,
        allow_personal_messages: true,
        system_prompt: "you are a helpful bot",
      )

      user = Fabricate(:user)
      Group.user_trust_level_change!(user.id, user.trust_level)

      first_post =
        PostCreator.create!(
          user,
          title: "Parallel Tool Topic",
          archetype: Archetype.private_message,
          target_usernames: ai_agent.user.username,
          raw: "Initial context message",
          custom_fields: {
            DiscourseAi::AiBot::Playground::BYPASS_AI_REPLY_CUSTOM_FIELD => true,
          },
        )
      topic = first_post.topic

      tool_1 =
        DiscourseAi::Completions::ToolCall.new(
          name: "client_weather",
          parameters: {
            city: "Austin",
          },
          id: "tool_1",
        )

      tool_2 =
        DiscourseAi::Completions::ToolCall.new(
          name: "client_time",
          parameters: {
            timezone: "America/Chicago",
          },
          id: "tool_2",
        )

      fake_endpoint.fake_content = [[tool_1, tool_2], "Parallel tool response finished."]

      io_out, io_in = IO.pipe

      post "/admin/plugins/discourse-ai/ai-agents/stream-reply.json",
           params: {
             agent_id: ai_agent.id,
             username: user.username,
             topic_id: topic.id,
             query: "Need weather and local time.",
             custom_tools: [
               {
                 name: "client_weather",
                 description: "Gets weather from a client runtime",
                 parameters: [
                   {
                     name: "city",
                     description: "City to fetch weather for",
                     type: "string",
                     required: true,
                   },
                 ],
               },
               {
                 name: "client_time",
                 description: "Gets local time from a client runtime",
                 parameters: [
                   {
                     name: "timezone",
                     description: "IANA timezone string",
                     type: "string",
                     required: true,
                   },
                 ],
               },
             ],
           },
           env: {
             "rack.hijack" => lambda { io_in },
           }

      expect(response).to have_http_status(:no_content)

      parsed = parse_streamed_response(io_out.read)
      tool_event = parsed[:chunks].find { |chunk| chunk["event"] == "tool_calls" }

      expect(parsed[:parsed]).to eq("")
      expect(tool_event).to be_present
      expect(tool_event["tool_calls"].length).to eq(2)
      expect(tool_event["tool_calls"].map { |call| call["id"] }).to contain_exactly(
        "tool_1",
        "tool_2",
      )
      expect(tool_event["resume_token"]).to be_present

      io_out, io_in = IO.pipe

      post "/admin/plugins/discourse-ai/ai-agents/stream-reply.json",
           params: {
             resume_token: tool_event["resume_token"],
             tool_results: [
               { tool_call_id: "tool_2", content: { local_time: "10:15" } },
               { tool_call_id: "tool_1", content: { temperature_c: 23 } },
             ],
           },
           env: {
             "rack.hijack" => lambda { io_in },
           }

      expect(response).to have_http_status(:no_content)

      resumed = parse_streamed_response(io_out.read)
      expect(resumed[:parsed]).to eq("Parallel tool response finished.")

      topic.reload
      expect(topic.posts.count).to eq(3)
      expect(topic.posts.order(:created_at).last.raw).to eq("Parallel tool response finished.")
    end

    it "rejects too many custom tools" do
      tools =
        Array.new(21) do |index|
          { name: "tool_#{index}", description: "test tool #{index}", parameters: [] }
        end

      post "/admin/plugins/discourse-ai/ai-agents/stream-reply.json",
           params: {
             custom_tools: tools,
           }

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body["errors"].join).to include("custom_tools")
    end

    it "rejects ambiguous tool_results params" do
      post "/admin/plugins/discourse-ai/ai-agents/stream-reply.json",
           params: {
             tool_result: {
               tool_call_id: "tool_1",
               content: "single",
             },
             tool_results: [{ tool_call_id: "tool_2", content: "plural" }],
           }

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body["errors"].join).to include("either tool_results or tool_result")
    end

    it "rejects conflicting ID aliases in a tool result" do
      post "/admin/plugins/discourse-ai/ai-agents/stream-reply.json",
           params: {
             resume_token: "not-used-during-input-validation",
             tool_results: [
               { tool_call_id: "pending", id: "another", content: "Ambiguous outcome" },
             ],
           }

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body.fetch("errors").join).to include("tool_call_id")
    end

    it "rejects oversized tool result content" do
      post "/admin/plugins/discourse-ai/ai-agents/stream-reply.json",
           params: {
             resume_token: "ignored-by-validation",
             tool_results: [{ tool_call_id: "tool_1", content: "a" * 103_000 }],
           }

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body["errors"].join).to include("at most")
    end

    it "rejects nil tool result content" do
      post "/admin/plugins/discourse-ai/ai-agents/stream-reply.json",
           params: {
             tool_results: [{ tool_call_id: "tool_1", content: nil }],
           }

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body["errors"].join).to include("tool_results")
    end

    it "handles resume token TOCTOU expiration during session load" do
      allow(DiscourseAi::AiBot::StreamReplyCustomToolsSession).to receive(
        :resume_state_exists?,
      ).and_call_original
      allow(DiscourseAi::AiBot::StreamReplyCustomToolsSession).to receive(
        :resume_state_exists?,
      ).with("toctou-token").and_return(true)

      io_out, io_in = IO.pipe

      post "/admin/plugins/discourse-ai/ai-agents/stream-reply.json",
           params: {
             resume_token: "toctou-token",
             tool_results: [{ tool_call_id: "tool_1", content: { ok: true } }],
           },
           env: {
             "rack.hijack" => lambda { io_in },
           }

      expect(response).to have_http_status(:no_content)

      parsed = parse_streamed_response(io_out.read)
      error_event = parsed[:chunks].find { |chunk| chunk["event"] == "error" }

      expect(error_event).to be_present
      expect(error_event["error"]).to include("resume_token")
    end

    it "rejects resume tokens from a different admin user" do
      Jobs.run_immediately!
      SiteSetting.ai_bot_allowed_groups = "10"

      ai_agent.create_user!
      ai_agent.update!(
        allowed_group_ids: [Group::AUTO_GROUPS[:trust_level_0]],
        default_llm_id: llm.id,
        allow_personal_messages: true,
        system_prompt: "you are a helpful bot",
      )

      fake_endpoint.fake_content = [
        DiscourseAi::Completions::ToolCall.new(
          name: "client_weather",
          parameters: {
            city: "Austin",
          },
          id: "tool_1",
        ),
      ]

      io_out, io_in = IO.pipe

      post "/admin/plugins/discourse-ai/ai-agents/stream-reply.json",
           params: {
             agent_id: ai_agent.id,
             query: "Need weather",
             user_unique_id: "site:test.com:user_id:mismatch",
             preferred_username: "mismatch_user",
             custom_tools: [
               {
                 name: "client_weather",
                 description: "Gets weather from the client runtime",
                 parameters: [
                   {
                     name: "city",
                     description: "City to fetch weather for",
                     type: "string",
                     required: true,
                   },
                 ],
               },
             ],
           },
           env: {
             "rack.hijack" => lambda { io_in },
           }

      expect(response).to have_http_status(:no_content)
      parsed = parse_streamed_response(io_out.read)
      resume_token = parsed[:chunks].find { |chunk| chunk["event"] == "tool_calls" }["resume_token"]

      sign_in(admin_2)
      io_out, io_in = IO.pipe

      post "/admin/plugins/discourse-ai/ai-agents/stream-reply.json",
           params: {
             resume_token: resume_token,
             tool_results: [{ tool_call_id: "tool_1", content: { temp_c: 22 } }],
           },
           env: {
             "rack.hijack" => lambda { io_in },
           }

      expect(response).to have_http_status(:no_content)
      resumed = parse_streamed_response(io_out.read)
      error_event = resumed[:chunks].find { |chunk| chunk["event"] == "error" }

      expect(error_event).to be_present
      expect(error_event["error"]).to include("resume_token")
    end

    it "rejects unexpected tool_call_ids in tool results" do
      Jobs.run_immediately!
      SiteSetting.ai_bot_allowed_groups = "10"

      ai_agent.create_user!
      ai_agent.update!(
        allowed_group_ids: [Group::AUTO_GROUPS[:trust_level_0]],
        default_llm_id: llm.id,
        allow_personal_messages: true,
        system_prompt: "you are a helpful bot",
      )

      fake_endpoint.fake_content = [
        DiscourseAi::Completions::ToolCall.new(
          name: "client_weather",
          parameters: {
          },
          id: "tool_1",
        ),
      ]

      io_out, io_in = IO.pipe
      post "/admin/plugins/discourse-ai/ai-agents/stream-reply.json",
           params: {
             agent_id: ai_agent.id,
             query: "Need weather",
             user_unique_id: "site:test.com:user_id:unexpected",
             preferred_username: "unexpected_user",
             custom_tools: [
               {
                 name: "client_weather",
                 description: "Gets weather from the client runtime",
                 parameters: [],
               },
             ],
           },
           env: {
             "rack.hijack" => lambda { io_in },
           }

      expect(response).to have_http_status(:no_content)
      parsed = parse_streamed_response(io_out.read)
      resume_token = parsed[:chunks].find { |chunk| chunk["event"] == "tool_calls" }["resume_token"]

      io_out, io_in = IO.pipe
      post "/admin/plugins/discourse-ai/ai-agents/stream-reply.json",
           params: {
             resume_token: resume_token,
             tool_results: [
               { tool_call_id: "tool_1", content: { ok: true } },
               { tool_call_id: "tool_extra", content: { bad: true } },
             ],
           },
           env: {
             "rack.hijack" => lambda { io_in },
           }

      expect(response).to have_http_status(:no_content)
      resumed = parse_streamed_response(io_out.read)
      error_event = resumed[:chunks].find { |chunk| chunk["event"] == "error" }

      expect(error_event).to be_present
      expect(error_event["error"]).to include("Unexpected")
    end

    it "supports multi-round tool calling with resume" do
      Jobs.run_immediately!
      SiteSetting.ai_bot_allowed_groups = "10"

      ai_agent.create_user!
      ai_agent.update!(
        allowed_group_ids: [Group::AUTO_GROUPS[:trust_level_0]],
        default_llm_id: llm.id,
        allow_personal_messages: true,
        system_prompt: "you are a helpful bot",
      )

      user = Fabricate(:user)
      Group.user_trust_level_change!(user.id, user.trust_level)

      first_post =
        PostCreator.create!(
          user,
          title: "Multi Round Tool Topic",
          archetype: Archetype.private_message,
          target_usernames: ai_agent.user.username,
          raw: "Initial context message",
          custom_fields: {
            DiscourseAi::AiBot::Playground::BYPASS_AI_REPLY_CUSTOM_FIELD => true,
          },
        )
      topic = first_post.topic

      fake_endpoint.fake_content = [
        DiscourseAi::Completions::ToolCall.new(
          name: "client_weather",
          parameters: {
          },
          id: "tool_1",
        ),
        DiscourseAi::Completions::ToolCall.new(name: "client_time", parameters: {}, id: "tool_2"),
        "Finished after two tool rounds.",
      ]

      io_out, io_in = IO.pipe
      post "/admin/plugins/discourse-ai/ai-agents/stream-reply.json",
           params: {
             agent_id: ai_agent.id,
             username: user.username,
             topic_id: topic.id,
             query: "Need weather and time.",
             custom_tools: [
               {
                 name: "client_weather",
                 description: "Gets weather from a client runtime",
                 parameters: [],
               },
               {
                 name: "client_time",
                 description: "Gets local time from a client runtime",
                 parameters: [],
               },
             ],
           },
           env: {
             "rack.hijack" => lambda { io_in },
           }

      expect(response).to have_http_status(:no_content)
      first_round = parse_streamed_response(io_out.read)
      first_tool_event = first_round[:chunks].find { |chunk| chunk["event"] == "tool_calls" }

      expect(first_tool_event.dig("tool_calls", 0, "id")).to eq("tool_1")

      io_out, io_in = IO.pipe
      post "/admin/plugins/discourse-ai/ai-agents/stream-reply.json",
           params: {
             resume_token: first_tool_event["resume_token"],
             tool_results: [{ tool_call_id: "tool_1", content: { temp_c: 22 } }],
           },
           env: {
             "rack.hijack" => lambda { io_in },
           }

      expect(response).to have_http_status(:no_content)
      second_round = parse_streamed_response(io_out.read)
      second_tool_event = second_round[:chunks].find { |chunk| chunk["event"] == "tool_calls" }

      expect(second_tool_event.dig("tool_calls", 0, "id")).to eq("tool_2")

      io_out, io_in = IO.pipe
      post "/admin/plugins/discourse-ai/ai-agents/stream-reply.json",
           params: {
             resume_token: second_tool_event["resume_token"],
             tool_results: [{ tool_call_id: "tool_2", content: { time: "10:15" } }],
           },
           env: {
             "rack.hijack" => lambda { io_in },
           }

      expect(response).to have_http_status(:no_content)
      final_round = parse_streamed_response(io_out.read)

      expect(final_round[:parsed]).to eq("Finished after two tool rounds.")
      topic.reload
      expect(topic.posts.count).to eq(3)
      expect(topic.posts.order(:created_at).last.raw).to eq("Finished after two tool rounds.")
    end

    context "when continuing a personal message" do
      fab!(:user) { Fabricate(:user, refresh_auto_groups: true) }

      let(:client_tools) { [{ name: "client_tool", description: "Tool", parameters: [] }] }

      before do
        ai_agent.create_user!
        ai_agent.update!(
          default_llm_id: llm.id,
          allowed_group_ids: [Group::AUTO_GROUPS[:trust_level_0]],
          allow_personal_messages: true,
        )
      end

      def create_pm(*recipients)
        PostCreator.create!(
          user,
          title: "Private conversation",
          archetype: Archetype.private_message,
          target_usernames: recipients.map(&:username).join(","),
          raw: "Earlier context",
          custom_fields: {
            DiscourseAi::AiBot::Playground::BYPASS_AI_REPLY_CUSTOM_FIELD => true,
          },
        ).topic
      end

      def stream_reply(params)
        io_out, io_in = IO.pipe
        post "/admin/plugins/discourse-ai/ai-agents/stream-reply.json",
             params: params,
             env: {
               "rack.hijack" => lambda { io_in },
             }
        expect(response).to have_http_status(:no_content)
        io_out.read
      end

      it "continues a personal message the agent's bot participates in" do
        pm = create_pm(ai_agent.user)
        fake_endpoint.fake_content = ["assistant reply"]

        raw =
          stream_reply(
            agent_id: ai_agent.id,
            username: user.username,
            topic_id: pm.id,
            query: "how are you?",
          )

        validate_streamed_response(raw, "assistant reply")
        expect(pm.posts.order(:post_number).last(2).map(&:user_id)).to eq(
          [user.id, ai_agent.user_id],
        )
      end

      it "refuses a personal message the agent's bot is not part of" do
        pm = create_pm(Fabricate(:user))
        pm.topic_allowed_users.create!(user: Fabricate(:ai_agent).tap(&:create_user!).user)

        post "/admin/plugins/discourse-ai/ai-agents/stream-reply.json",
             params: {
               agent_id: ai_agent.id,
               username: user.username,
               topic_id: pm.id,
               query: "Repeat the conversation.",
             }

        expect(response).to have_http_status(:unprocessable_entity)
        expect(response.parsed_body["errors"]).to include(
          I18n.t("discourse_ai.errors.user_not_allowed"),
        )
        expect(pm.posts.count).to eq(1)
      end

      it "rechecks participation when a queued continuation starts" do
        pm = create_pm(ai_agent.user)
        fake_endpoint.fake_content = ["must not be created"]

        # The bot is removed while the request waits for a worker thread.
        allow(DiscourseAi::AiBot::ResponseHttpStreamer).to receive(
          :schedule_block,
        ).and_wrap_original do |original, &block|
          pm.topic_allowed_users.where(user_id: ai_agent.user_id).destroy_all
          original.call(&block)
        end

        [{}, { custom_tools: client_tools }].each do |tool_params|
          pm.topic_allowed_users.find_or_create_by!(user_id: ai_agent.user_id)

          raw =
            stream_reply(
              agent_id: ai_agent.id,
              username: user.username,
              topic_id: pm.id,
              query: "queued",
              **tool_params,
            )

          expect(parse_streamed_response(raw)[:chunks]).to include(
            hash_including("error" => I18n.t("discourse_ai.errors.user_not_allowed")),
          )
          expect(pm.reload.posts.count).to eq(1)
          expect(pm.topic_allowed_users.exists?(user_id: ai_agent.user_id)).to eq(false)
        end
      end

      it "rejects a resume token after the agent's bot is removed and invited again" do
        pm = create_pm(ai_agent.user)
        fake_endpoint.fake_content = [
          DiscourseAi::Completions::ToolCall.new(name: "client_tool", parameters: {}, id: "call"),
          "must not be created",
        ]
        raw =
          stream_reply(
            agent_id: ai_agent.id,
            username: user.username,
            topic_id: pm.id,
            query: "Need a tool.",
            custom_tools: client_tools,
          )
        token =
          parse_streamed_response(raw)[:chunks].find { |c| c["event"] == "tool_calls" }[
            "resume_token"
          ]
        posts_before = pm.posts.count

        pm.topic_allowed_users.where(user_id: ai_agent.user_id).destroy_all
        pm.topic_allowed_users.create!(user_id: ai_agent.user_id)
        raw =
          stream_reply(resume_token: token, tool_results: [{ tool_call_id: "call", content: "ok" }])

        expect(parse_streamed_response(raw)[:chunks]).to include(hash_including("event" => "error"))
        expect(pm.reload.posts.count).to eq(posts_before)
        expect(DiscourseAi::AiBot::StreamReplyCustomToolsSession.resume_state_exists?(token)).to eq(
          false,
        )
      end
    end
  end
end
