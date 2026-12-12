# frozen_string_literal: true

module DiscourseAi::AiBot
  class ExternalBotConnection
    def self.store_key(agent)
      "external_agent_api_keys:#{agent.id}"
    end

    def initialize(agent, guardian)
      @agent = agent
      @guardian = guardian
      @store = PluginStore.new(DiscourseAi::PLUGIN_NAME)
    end

    def connect_existing_bot!(generate_api_key:)
      AiAgent.transaction do
        @agent.save!
        yield
        create_api_key! if generate_api_key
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
        raise Discourse::InvalidAccess unless @agent.interactive_speaker?

        create_api_key!
      end
    end

    def disconnect!(revoke_api_keys:)
      @agent.with_lock do
        @agent.destroy!
        revoke_api_keys! if revoke_api_keys
        @store.remove(store_key)
        yield
      end
    end

    private

    def create_api_key!
      key = ApiKey.create!(user: @agent.user, created_by: @guardian.user, **api_key_attributes)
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
