# frozen_string_literal: true

module Jobs
  class DeliverPushNotification < ::Jobs::Base
    def execute(args)
      payload = args[:payload].with_indifferent_access
      return if payload[:expires_at] && payload[:expires_at] <= Time.current.to_i

      token = args[:localization_wait_token]
      return if token && !PushNotificationLocalizationWait.claim(payload[:post_id], token)

      begin
        deliver(args, payload, held: token.present?)
      rescue StandardError
        # Lets the retry or the wait limit's delivery send it instead.
        PushNotificationLocalizationWait.unclaim(payload[:post_id], token) if token
        raise
      end
    end

    private

    def deliver(args, payload, held:)
      user = User.find_by(id: args[:user_id])
      push_window = SiteSetting.push_notification_time_window_mins
      if !user&.active? ||
           (
             !args[:bypass_time_window] && push_window > 0 &&
               user.seen_since?(push_window.minutes.ago)
           )
        return
      end

      return if user.suspended? || user.do_not_disturb?

      # A mention can be added by editing a previously read post. Its own
      # notification is marked read on a new view or explicit dismissal.
      if args[:mention_notification_id]
        return unless user.notifications.exists?(id: args[:mention_notification_id], read: false)
      end

      content = PushNotificationContent.for(user, payload)
      return if !content.visible? || (args[:skip_if_read] && !content.unread?)

      if SiteSetting.content_localization_enabled
        post = Post.includes(:localizations).find_by(id: payload[:post_id]) if payload[:post_id]
        topic = post&.topic || (Topic.find_by(id: payload[:topic_id]) if payload[:topic_id])

        return if !held && localization_pending?(post, user) && held?(post, user, args)

        translated =
          I18n.with_locale(user.effective_locale) do
            ContentLocalization.translated_notification_fields(
              topic: topic,
              post: post,
              scope: user.guardian,
            )
          end
        translated.delete(:excerpt) if args[:keep_excerpt]
        payload.merge!(translated)
      end

      if user.push_subscriptions.with_unexpired_login.exists?
        PushNotificationPusher.push(user, payload.deep_dup)
      end
      HubPushNotificationPusher.push(user, payload.deep_dup)
    end

    # Translations are usually stored seconds after the post, so a push sent right
    # away would carry the original text. Plugins producing translations decide
    # whether one is still on its way for this recipient.
    def localization_pending?(post, user)
      return false if post.nil?
      return false if SiteSetting.push_notification_localization_max_wait_mins <= 0
      return false if !ContentLocalization.automatically_translate?(user.guardian)
      return false if ContentLocalization.understands?(post.locale, user.guardian)
      return false if PushNotificationLocalizationWait.done?(post.id)

      DiscoursePluginRegistry.apply_modifier(
        :deliver_push_notification_localization_pending,
        false,
        post,
        user,
      )
    end

    def held?(post, user, args)
      token =
        PushNotificationLocalizationWait.hold(
          post_id: post.id,
          locale: user.effective_locale,
          job_args: args,
        )

      # A translation stored between the check and the hold has already fired its
      # release, so look again rather than wait for the limit.
      begin
        post.reload
        still_pending = localization_pending?(post, user)
      rescue StandardError
        # Otherwise the held push would be sent alongside this job's retry.
        raise if PushNotificationLocalizationWait.claim(post.id, token)
        return true
      end

      still_pending || !PushNotificationLocalizationWait.claim(post.id, token)
    end
  end
end
