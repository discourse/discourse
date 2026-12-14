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

  def self.setup_for(agents, site_groups:, guardian:, include_bot_roles: false)
    return {} if agents.empty?

    grant_associations = include_bot_roles ? { bot_role_grants: :granted_by } : :bot_role_grants
    ActiveRecord::Associations::Preloader.new(
      records: agents,
      associations: {
        user: grant_associations,
      },
    ).call

    user = guardian.user
    user_ids = agents.filter_map(&:user_id)
    store_keys =
      agents.to_h { |agent| [agent.id, DiscourseAi::AiBot::ExternalBotConnection.store_key(agent)] }
    copied_keys =
      agents.to_h do |agent|
        [agent.id, DiscourseAi::AiBot::ExternalBotConnection.instructions_copied_key(agent)]
      end
    tracked = PluginStore.get_all(DiscourseAi::PLUGIN_NAME, store_keys.values + copied_keys.values)
    active_keys =
      ApiKey
        .active
        .where(user_id: user_ids)
        .pluck(:user_id, :id, :scope_mode, :last_used_at)
        .group_by(&:first)
    # Posts from before the connection say nothing about the service. User#last_posted_at skips PMs.
    last_posted_at =
      Post
        .joins(
          "JOIN ai_agents ON ai_agents.user_id = posts.user_id AND posts.created_at >= ai_agents.created_at",
        )
        .where(ai_agents: { id: agents.map(&:id) })
        .group("ai_agents.id")
        .maximum(:created_at)
    feature_enabled = AiAgent.automatic_user_provisioning_enabled?
    in_site_groups = user.in_any_groups?(site_groups.map { |group| group[:id] })

    agents.to_h do |agent|
      keys = active_keys.fetch(agent.user_id, [])
      global_keys = keys.count { |_, _, mode, _| mode == "global" }
      bot_available = !!agent.interactive_speaker?
      generated_ids = tracked.fetch(store_keys[agent.id], []).to_set
      [
        agent.id,
        {
          feature_enabled:,
          bot_available:,
          # The conversations page picks another bot when this agent is not offered to the viewer.
          can_talk:
            feature_enabled && bot_available && global_keys > 0 && agent.enabled? &&
              agent.allow_personal_messages? && in_site_groups &&
              user.in_any_groups?(agent.allowed_group_ids),
          trust_level: agent.user&.trust_level,
          last_posted_at: last_posted_at[agent.id],
          site_groups:,
          api_keys: {
            active: keys.size,
            global: global_keys,
            last_used_at: keys.filter_map(&:last).max,
          },
          generated_keys: keys.count { |_, id| generated_ids.include?(id) },
          instructions_copied: tracked.fetch(copied_keys[agent.id], false),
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
    data = @options.fetch(:setup)
    if @options[:include_bot_roles] && scope.can_view_bot_roles?(object.user)
      pending = BotAdminConfirmation.pending(object.user)
      agent_origin = pending&.at_destination?("ai_external_agent", object.id)
      email_pending = pending&.email_summary
      data.merge(
        bot_roles:
          BotRoleStateSerializer.new(
            object.user,
            root: false,
            scope:,
            pending_admin: email_pending,
          ).as_json,
        pending_admin_confirmation: !!(agent_origin && email_pending),
        unfinished_admin_verification: !!(agent_origin && pending.two_factor?),
      )
    else
      data
    end
  end
end
