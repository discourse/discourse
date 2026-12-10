# frozen_string_literal: true

module DiscourseAi::AiBot
  class ExternalBotConnection
    def self.store_key(agent)
      "external_agent_api_keys:#{agent.id}"
    end

    def self.instructions_copied_key(agent)
      "external_agent_instructions_copied:#{agent.id}"
    end

    def initialize(agent, guardian)
      @agent = agent
      @guardian = guardian
      @store = PluginStore.new(DiscourseAi::PLUGIN_NAME)
    end

    def connect_existing_bot!(generate_api_key:)
      raise Discourse::InvalidAccess if !@agent.new_record?

      if generate_api_key && @agent.user_id
        ApiKey.with_authorized_target!(@guardian, @agent.user_id) do |bot, actor|
          @agent.user = bot
          @agent.save!
          yield
          create_api_key!(bot, actor)
        end
      else
        AiAgent.transaction do
          @agent.user&.lock!
          @agent.save!
          yield
          nil
        end
      end
    end

    def connect_new_bot(username:, trust_level:, generate_api_key:, on_connect:, &handlers)
      bot_params = {
        name: @agent.name,
        username:,
        trust_level:,
        interactive_bot: true,
        api_key: (api_key_attributes if generate_api_key),
      }
      after_creation = ->(user, key) do
        @agent.user = user
        @agent.save!
        record_api_key!(key) if key
        on_connect.call
      end

      User::CreateBot.call(
        { params: bot_params, guardian: @guardian, options: { after_creation: } },
        &handlers
      )
    end

    def generate_api_key!
      raise Discourse::InvalidAccess unless @agent.external_bot?

      @agent.with_lock do
        raise Discourse::InvalidAccess unless @agent.user_id
        ApiKey.with_authorized_target!(@guardian, @agent.user_id) do |bot, actor|
          @agent.user = bot
          raise Discourse::InvalidAccess unless @agent.interactive_speaker?
          yield bot, actor
          create_api_key!(bot, actor)
        end
      end
    end

    def mark_instructions_copied!
      raise Discourse::NotFound unless @agent.external_bot?
      @agent.with_lock { @store.set(self.class.instructions_copied_key(@agent), true) }
    end

    def disconnect!(revoke_api_keys:, revoke_roles: false, cancel_pending_admin: true)
      @agent.with_lock do
        bot = @agent.user
        if bot
          bot.lock!
          revoke_managed_roles!(bot) if revoke_roles
          if cancel_pending_admin
            BotAdminConfirmation.invalidate!(bot.id, destination: ["ai_external_agent", @agent.id])
          end
        end
        @agent.destroy!
        revoke_api_keys! if revoke_api_keys
        @store.remove(store_key)
        @store.remove(self.class.instructions_copied_key(@agent))
        yield
      end
    end

    private

    def create_api_key!(bot, actor)
      ApiKey.ensure_can_issue!(actor, bot)
      key = ApiKey.create!(user: bot, created_by: actor, **api_key_attributes)
      StaffActionLogger.new(@guardian.user).log_api_key(
        key,
        UserHistory.actions[:api_key_create],
        changes: key.saved_changes,
      )
      record_api_key!(key)
      key
    end

    def record_api_key!(key)
      if !@store.set(store_key, key_ids + [key.id])
        raise Discourse::InvalidParameters.new(:generate_api_key)
      end
    end

    def revoke_managed_roles!(bot)
      if @guardian.bot_role_api_request?
        raise Discourse::InvalidAccess.new(nil, nil, custom_message: "bot_roles.browser_required")
      end

      bot.bot_role_grants.each do |grant|
        next if !grant.flag_set?

        User::RevokeBotRole.call(
          params: {
            bot_id: bot.id,
            role: grant.role,
            expected_grant_id: grant.id,
          },
          guardian: @guardian,
        ) do
          on_failed_policy(:matches_expected_grant) { raise BotRoleGrant::StaleGrant }
          on_failure { raise Discourse::InvalidAccess }
        end
      end
    end

    def revoke_api_keys!
      logger = StaffActionLogger.new(@guardian.user)
      ApiKey
        .active
        .where(user_id: @agent.user_id, id: key_ids)
        .lock
        .find_each do |key|
          key.update!(revoked_at: Time.current)
          logger.log_api_key_revoke(key)
        end
    end

    def api_key_attributes
      {
        description:
          I18n.t("discourse_ai.ai_bot.agents.api_key_description", name: @agent.name).truncate(255),
        scope_mode: "global",
      }
    end

    def key_ids
      @store.get(store_key) || []
    end

    def store_key
      self.class.store_key(@agent)
    end
  end
end
