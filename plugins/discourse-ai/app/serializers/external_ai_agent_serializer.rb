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
             :user

  def features
    object.features.map do |feature|
      { id: feature.module_id, module_name: feature.module_name, name: feature.name }
    end
  end

  def user
    return if object.user.blank?

    json = BasicUserSerializer.new(object.user, root: false).as_json
    return json if !@options[:include_key_status]

    keys = ApiKey.active.where(user_id: object.user_id)
    last_used_at = keys.maximum(:last_used_at)
    json.merge(
      available: !!object.interactive_speaker?,
      has_api_key: last_used_at.present? || keys.exists?,
      last_used_at:,
    )
  end
end
