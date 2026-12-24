# frozen_string_literal: true

RSpec.describe "External bot connections" do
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
    expect(response.parsed_body.dig("ai_agent", "setup", "pending_admin_confirmation")).to eq(true)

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
