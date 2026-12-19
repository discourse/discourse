# frozen_string_literal: true

# What a push notification is about. Plugins pushing content other than posts
# answer through the modifiers.
class PushNotificationContent
  def initialize(user, payload)
    @user = user
    @payload = payload.with_indifferent_access
  end

  def visible?
    DiscoursePluginRegistry.apply_modifier(
      :push_notification_content_visible,
      post_visible?,
      @user,
      @payload,
    )
  end

  # False for content that has no read state, like an invite.
  def unread?
    DiscoursePluginRegistry.apply_modifier(
      :push_notification_content_unread,
      post_unread?,
      @user,
      @payload,
    )
  end

  private

  def post_visible?
    return true if @payload[:post_id].blank?

    post = Post.find_by(id: @payload[:post_id])
    post&.topic.present? && !post.user_deleted && @user.guardian.can_see?(post)
  end

  def post_unread?
    return false if @payload[:topic_id].blank? || @payload[:post_number].blank?

    !TopicUser.exists?(
      user_id: @user.id,
      topic_id: @payload[:topic_id],
      last_read_post_number: @payload[:post_number]..,
    )
  end
end
