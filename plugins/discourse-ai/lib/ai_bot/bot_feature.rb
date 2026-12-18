# frozen_string_literal: true

module DiscourseAi::AiBot
  class BotFeature
    def as_json
      enabled = AiAgent.automatic_user_provisioning_enabled?
      summary = { enabled:, sidebar_link: SiteSetting.ai_bot_add_to_community_section }
      return summary if enabled

      agent_groups = groups_with_agent_counts
      group_ids = agent_groups.pluck(:id)
      shared_agents =
        enabled_llm_agents_for_personal_messages.select do |agent|
          agent.allowed_group_ids.intersect?(group_ids)
        end
      summary.merge(
        can_enable:
          SiteSetting.ai_bot_enabled ||
            DiscourseAi::Configuration::Feature.can_enable_setting?(:ai_bot_enabled),
        allowed_groups:,
        ai_agents: shared_agents.size,
        agent_groups:,
        bot_accounts_to_create: agents_without_bot_accounts.size,
        models: model_names(shared_agents),
        header_button: SiteSetting.ai_bot_add_to_header,
      )
    end

    def allowed_groups
      @allowed_groups ||=
        Group
          .where(id: SiteSetting.ai_bot_allowed_groups_map)
          .where.not(id: Group::AUTO_GROUPS[:anonymous_users])
          .order(:id)
          .pluck(:id, :name, :full_name)
          .map { |id, name, full_name| { id:, name:, full_name: } }
    end

    private

    def enabled_llm_agents
      @enabled_llm_agents ||= AiAgent.with_llm_replies.where(enabled: true).includes(:user).to_a
    end

    def enabled_llm_agents_for_personal_messages
      @enabled_llm_agents_for_personal_messages ||=
        begin
          available_tools = DiscourseAi::Agents::Agent.all_available_tools
          system_classes = DiscourseAi::Agents::Agent.system_agents_by_id

          enabled_llm_agents.select do |agent|
            next false if !agent.allow_personal_messages?
            next false if !agent.user && !agent.provisions_bot_user?
            next true unless agent.system?
            system_classes[agent.id]&.required_tools_available?(available_tools)
          end
        end
    end

    def agents_without_bot_accounts
      enabled_llm_agents.select { |agent| agent.user.nil? && agent.provisions_bot_user? }
    end

    def groups_with_agent_counts
      counts =
        enabled_llm_agents_for_personal_messages
          .flat_map { |agent| agent.allowed_group_ids.uniq }
          .tally
      Group
        .where(id: counts.keys)
        .where.not(id: Group::AUTO_GROUPS[:anonymous_users])
        .pluck(:id, :name, :full_name)
        .map { |id, name, full_name| { id:, name:, full_name:, count: counts.fetch(id) } }
        .sort_by { |group| [-group[:count], group[:id]] }
    end

    def model_names(agents)
      model_ids =
        agents.filter_map do |agent|
          agent.default_llm_id.presence ||
            (SiteSetting.ai_default_llm_model.presence unless agent.force_default_llm?)
        end
      if agents.any? { |agent| !agent.force_default_llm? }
        model_ids.concat(LlmModel.enabled_chat_bot_ids)
      end
      LlmModel.where(id: model_ids).distinct.order(:display_name).pluck(:display_name)
    end
  end
end
