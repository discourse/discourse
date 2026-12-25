# frozen_string_literal: true

# Plugins can supply their own content with visible? and unread? checks.
class PushNotificationContent
  def self.for(user, payload)
    payload = payload.with_indifferent_access
    DiscoursePluginRegistry.apply_modifier(
      :push_notification_content,
      new(user, payload),
      user,
      payload,
    )
  end

  def initialize(user, payload)
    @user = user
    @payload = payload
  end

  def visible?
    return true if @payload[:post_id].blank?

    post = Post.find_by(id: @payload[:post_id])
    post&.topic.present? && !post.user_deleted &&
      @user.guardian.can_receive_post_notifications?(post)
  end

  def unread?
    return false if @payload[:topic_id].blank? || @payload[:post_number].blank?

    if @payload[:notification_type] == Notification.types[:mentioned]
      return(
        !PostTiming.exists?(
          user_id: @user.id,
          topic_id: @payload[:topic_id],
          post_number: @payload[:post_number],
        )
      )
    end

    !TopicUser.exists?(
      user_id: @user.id,
      topic_id: @payload[:topic_id],
      last_read_post_number: @payload[:post_number]..,
    )
  end
end
