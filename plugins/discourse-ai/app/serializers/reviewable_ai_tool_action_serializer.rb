# frozen_string_literal: true

class ReviewableAiToolActionSerializer < ReviewableSerializer
  target_attributes :tool_name, :post_id, :bot_user_id, :ai_agent_id
  payload_attributes :agent_name, :reason, :llm_model_id

  attributes :cooked, :tool_parameters

  def tool_parameters
    object.target&.redacted_tool_parameters
  end

  def cooked
    post_id = object.target&.post_id
    Post.find_by(id: post_id)&.cooked if post_id
  end
end
