# frozen_string_literal: true

if defined?(DiscourseAutomation)
  module DiscourseAutomation::LlmReport
  end

  DiscourseAutomation::Scriptable.add("llm_report") do
    version 1
    triggerables %i[recurring]

    field :sender, component: :user, required: true
    field :receivers, component: :email_group_user
    field :topic_id, component: :text
    field :title, component: :text
    field :days, component: :text, required: true, default_value: 7
    field :offset, component: :text, required: true, default_value: 0
    field :instructions,
          component: :message,
          required: true,
          default_value: DiscourseAi::Automation::ReportRunner.default_instructions
    field :sample_size, component: :text, required: true, default_value: 100
    field :tokens_per_post, component: :text, required: true, default_value: 150

    field :agent_id,
          component: :choices,
          required: true,
          default_value:
            DiscourseAi::Agents::Agent.system_agents[DiscourseAi::Agents::ReportRunner],
          extra: {
            content:
              DiscourseAi::Automation.available_agent_choices(
                require_user: false,
                require_default_llm: false,
              ),
          }
    field :model,
          component: :choices,
          required: true,
          extra: {
            content: DiscourseAi::Automation.available_models,
          }

    field :priority_group, component: :group
    field :categories, component: :categories
    field :tags, component: :tags

    field :exclude_categories, component: :categories
    field :exclude_tags, component: :tags

    field :allow_secure_categories, component: :boolean

    if SiteSetting.ai_llm_temperature_top_p_enabled
      field :top_p, component: :text
      field :temperature, component: :text
    end

    field :suppress_notifications, component: :boolean
    field :debug_mode, component: :boolean

    script do |context, fields, automation|
      sender_field = fields["sender"] || {}
      sender_id = Array(sender_field["user_ids"]).first.to_i
      sender = sender_field["value"]
      receivers_field = fields["receivers"] || {}
      receiver_values = Array(receivers_field["value"])
      receiver_ids = receivers_field["user_ids"]
      receiver_ids = nil unless receiver_ids.is_a?(Array) &&
        receiver_ids.length == receiver_values.length

      receiver_user_ids = []
      group_or_email_receivers = []
      receiver_values.each_with_index do |entry, index|
        id = receiver_ids ? receiver_ids[index].to_i : 0
        if id != 0
          receiver_user_ids << id
        elsif entry.present?
          group_or_email_receivers << entry
        end
      end
      receiver_user_ids.uniq!
      group_or_email_receivers.uniq!
      topic_id = fields.dig("topic_id", "value")
      title = fields.dig("title", "value")
      model = fields.dig("model", "value")
      category_ids = fields.dig("categories", "value")
      tags = fields.dig("tags", "value")
      allow_secure_categories = !!fields.dig("allow_secure_categories", "value")
      debug_mode = !!fields.dig("debug_mode", "value")
      sample_size = fields.dig("sample_size", "value")
      instructions = fields.dig("instructions", "value")
      days = fields.dig("days", "value")
      offset = fields.dig("offset", "value").to_i
      priority_group = fields.dig("priority_group", "value")
      tokens_per_post = fields.dig("tokens_per_post", "value")
      agent_id = fields.dig("agent_id", "value")

      exclude_category_ids = fields.dig("exclude_categories", "value")
      exclude_tags = fields.dig("exclude_tags", "value")

      top_p = fields.dig("top_p", "value")
      if top_p == "" || top_p.nil?
        top_p = nil
      else
        top_p = top_p.to_f
      end

      temperature = fields.dig("temperature", "value")
      if temperature == "" || temperature.nil?
        temperature = nil
      else
        temperature = temperature.to_f
      end

      # Backwards-compat for scripts created before this field was added.
      if agent_id == "" || agent_id.nil?
        agent_id = DiscourseAi::Agents::Agent.system_agents[DiscourseAi::Agents::ReportRunner]
      end

      suppress_notifications = !!fields.dig("suppress_notifications", "value")
      DiscourseAi::Automation::ReportRunner.run!(
        sender_id: sender_id != 0 ? sender_id : nil,
        sender_username: sender_id != 0 ? nil : sender,
        receiver_user_ids: receiver_user_ids,
        receivers: group_or_email_receivers,
        topic_id: topic_id,
        title: title,
        agent_id: agent_id,
        model: model,
        category_ids: category_ids,
        tags: tags,
        allow_secure_categories: allow_secure_categories,
        debug_mode: debug_mode,
        sample_size: sample_size,
        instructions: instructions,
        days: days,
        offset: offset,
        priority_group_id: priority_group,
        tokens_per_post: tokens_per_post,
        exclude_category_ids: exclude_category_ids,
        exclude_tags: exclude_tags,
        temperature: temperature,
        top_p: top_p,
        suppress_notifications: suppress_notifications,
        automation: self.automation,
      )
    rescue => e
      Discourse.warn_exception e, message: "Error running LLM report!"
      if Rails.env.development?
        p e
        puts e.backtrace
      end
    end
  end
end
