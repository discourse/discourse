# frozen_string_literal: true

class ExternalAiAgentSerializer < ApplicationSerializer
  attributes :id,
             :name,
             :description,
             :enabled,
             :external_bot,
             :user_id,
             :allowed_group_ids,
             :allow_personal_messages,
             :allow_topic_mentions,
             :allow_chat_direct_messages,
             :allow_chat_channel_mentions,
             :title_llm_model_id,
             :features,
             :user,
             :setup

  def self.setup_for(agents, site_groups:)
    return {} if agents.empty?

    user_ids = agents.filter_map(&:user_id)
    store_keys =
      agents.to_h { |agent| [agent.id, DiscourseAi::AiBot::ExternalBotConnection.store_key(agent)] }
    tracked = PluginStore.get_all(DiscourseAi::PLUGIN_NAME, store_keys.values)
    active_keys =
      ApiKey
        .active
        .where(user_id: user_ids)
        .pluck(:user_id, :id, :scope_mode, :last_used_at)
        .group_by(&:first)
    # User#last_posted_at does not include personal messages.
    last_posted_at = Post.where(user_id: user_ids).group(:user_id).maximum(:created_at)
    feature_enabled = AiAgent.automatic_user_provisioning_enabled?

    agents.to_h do |agent|
      keys = active_keys.fetch(agent.user_id, [])
      generated_ids = tracked.fetch(store_keys[agent.id], []).to_set
      [
        agent.id,
        {
          feature_enabled:,
          bot_available: !!agent.interactive_speaker?,
          trust_level: agent.user&.trust_level,
          last_replied_at: last_posted_at[agent.user_id],
          site_groups:,
          api_keys: {
            active: keys.size,
            global: keys.count { |_, _, mode, _| mode == "global" },
            last_used_at: keys.filter_map(&:last).max,
          },
          generated_keys: keys.count { |_, id| generated_ids.include?(id) },
        },
      ]
    end
  end

  def features
    object.features.map do |feature|
      { id: feature.module_id, module_name: feature.module_name, name: feature.name }
    end
  end

  def user
    BasicUserSerializer.new(object.user, root: false).as_json if object.user
  end

  def setup
    @options.fetch(:setup)
  end
end
