# frozen_string_literal: true

module DiscourseAi
  class LlmDeletion
    DEFAULT_SETTING = :ai_default_llm_model

    class Blocked < StandardError
    end

    def initialize(model)
      @model = model
    end

    def preview
      clear_site_default = site_default?
      ensure_site_default_can_be_cleared! if clear_site_default

      agent_list = agents.order(:id).pluck(:id, :name)
      agent_names = agent_list.map(&:last).sort
      blockers = other_users
      raise_if_in_use!(agent_names | blockers) if blockers.present?

      return { clear_site_default: true } if clear_site_default && agent_list.empty?
      return { agent_names: } if agent_list.empty?

      { agent_names:, agent_list_token: token_for(agent_list), clear_site_default: }
    end

    def destroy!(agent_list_token:, clear_site_default:, actor:)
      clearing_default = false
      LlmModel.transaction do
        @model = LlmModel.lock.find(@model.id)

        if clear_site_default
          stored_default = SiteSetting.where(name: DEFAULT_SETTING).lock.pick(:value)
          if !site_default? || (stored_default && stored_default.to_i != @model.id)
            raise Blocked, I18n.t("discourse_ai.llm.delete_site_default_changed")
          end
        else
          ensure_not_site_default!
        end

        blockers = other_users
        raise_if_in_use!(agents.pluck(:name) | blockers) if blockers.present?

        reassigned_agents = reassign_agents!(agent_list_token) if agent_list_token.present?
        raise_if_in_use!(agents.pluck(:name) | other_users)
        ensure_site_default_can_be_cleared! if clear_site_default
        @model.destroy!

        if clear_site_default
          clearing_default = true
          SiteSetting.set_and_log(DEFAULT_SETTING, "", actor)
        end

        reassigned_agents.present? ? { agent_ids: reassigned_agents } : {}
      end
    rescue StandardError
      SiteSetting.refresh!(refresh_theme_site_settings: false) if clearing_default
      raise
    end

    private

    def agents
      AiAgent.where(default_llm_id: @model.id)
    end

    def ensure_not_site_default!
      raise Blocked, I18n.t("discourse_ai.llm.delete_site_default") if site_default?
    end

    def site_default?
      SiteSetting.ai_default_llm_model.to_i == @model.id
    end

    def ensure_site_default_can_be_cleared!
      if SiteSetting.shadowed_settings.include?(DEFAULT_SETTING) || other_users.present? ||
           site_default_in_use?
        raise Blocked, I18n.t("discourse_ai.llm.delete_site_default_in_use")
      end

      SiteSetting.type_supervisor.to_db_value(DEFAULT_SETTING, "")
    rescue Discourse::InvalidParameters
      raise Blocked, I18n.t("discourse_ai.llm.delete_site_default_in_use")
    end

    def site_default_in_use?
      return true if SiteSetting.ai_bot_enabled && LlmModel.enabled_chat_bot_ids.include?(@model.id)
      return false if !LlmModel.where.not(id: @model.id).exists?

      inheriting_agents = AiAgent.with_llm_replies.where(default_llm_id: [nil, @model.id])
      return true if inheriting_agents.exists?(enabled: true, system: false)

      active_feature_agents =
        Configuration::Module
          .all
          .select(&:enabled?)
          .flat_map(&:features)
          .select(&:enabled?)
          .flat_map(&:agent_ids)

      inheriting_agents.exists?(id: active_feature_agents)
    end

    def other_users
      names = @model.vision_dependents.order(:display_name).pluck(:display_name)
      names.concat(
        AiAgent
          .where(rag_llm_model_id: @model.id)
          .or(AiAgent.where(title_llm_model_id: @model.id))
          .pluck(:name),
      )
      names.concat(AiTool.where(rag_llm_model_id: @model.id).pluck(:name))

      spam = AiModerationSetting.find_by(setting_type: :spam, llm_model_id: @model.id)
      names << I18n.t("js.discourse_ai.llms.usage.ai_spam") if spam

      if defined?(DiscourseAutomation::Automation)
        names.concat(
          DiscourseAutomation::Automation
            .joins(:fields)
            .where(script: "llm_report", discourse_automation_fields: { name: "model" })
            .where("discourse_automation_fields.metadata ->> 'value' = ?", @model.id.to_s)
            .pluck(:name),
        )
      end

      names
    end

    def token_for(agent_list)
      Digest::SHA256.hexdigest(agent_list.to_json)
    end

    def reassign_agents!(agent_list_token)
      confirmed_agents = agents.order(:id).lock.includes(:rag_document_sources).to_a
      if agent_list_token != token_for(confirmed_agents.map { |agent| [agent.id, agent.name] })
        raise Blocked, I18n.t("discourse_ai.llm.delete_agents_changed")
      end

      confirmed_agents.map do |agent|
        agent.update!(default_llm_id: nil)
        agent.id
      rescue ActiveRecord::RecordInvalid => error
        raise Blocked,
              I18n.t(
                "discourse_ai.llm.delete_agent_update_failed",
                agent: agent.name,
                errors: error.record.errors.full_messages.to_sentence,
              )
      end
    end

    def raise_if_in_use!(names)
      return if names.empty?

      raise Blocked,
            I18n.t("discourse_ai.llm.delete_failed", settings: names.join(", "), count: names.size)
    end
  end
end
