# frozen_string_literal: true

class ReviewableAiToolActionSerializer < ReviewableSerializer
  target_attributes :tool_name, :post_id, :bot_user_id, :ai_agent_id
  create_attribute :tool_parameters, "object.target&.public_tool_parameters"
  payload_attributes :agent_name, :reason, :llm_model_id

  attributes :cooked, :execution

  def include_execution?
    object.payload&.fetch("tool_execution", nil).present?
  end

  def execution
    execution = object.payload.fetch("tool_execution")
    status = execution.fetch("status")
    details = { status: }
    if scope.is_admin?
      if status == "succeeded"
        details[:theme_name] = execution.dig("result", "theme", "name")
      elsif status == "failed"
        details[:error] = execution.dig("result", "error")
      end
    end
    details.compact
  end

  def cooked
    post = object.target_post
    topic = post&.topic
    return if !topic || !scope.can_see_topic?(topic) || !scope.can_see?(post)
    if topic.private_message? &&
         !Topic.private_messages_for_user(scope.user).exists?(id: post.topic_id)
      return
    end

    post.cooked
  end
end
