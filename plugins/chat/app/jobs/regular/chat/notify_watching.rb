# frozen_string_literal: true

module Jobs
  module Chat
    class NotifyWatching < ::Jobs::Base
      def execute(args = {})
        @chat_message =
          ::Chat::Message.includes(:user, chat_channel: :chatable).find_by(
            id: args[:chat_message_id],
          )
        return if @chat_message.nil?

        @creator = @chat_message.user
        @chat_channel = @chat_message.chat_channel
        @is_direct_message_channel = @chat_channel.direct_message_channel?

        always_notification_level = ::Chat::UserChatChannelMembership::NOTIFICATION_LEVELS[:always]
        members =
          ::Chat::UserChatChannelMembership
            .includes(user: :groups)
            .joins(user: :user_option)
            .where(user_option: { chat_enabled: true })
            .where.not(user_id: args[:except_user_ids])
            .where(chat_channel_id: @chat_channel.id)
            .where(following: true)
            .where(
              "notification_level = :always OR users.id IN (SELECT user_id FROM user_chat_thread_memberships WHERE thread_id = :thread_id AND notification_level = :watching)",
              always: always_notification_level,
              thread_id: @chat_message.thread_id,
              watching: ::Chat::NotificationLevels.all[:watching],
            )
            .merge(User.not_suspended)

        user_ids = members.map(&:user_id)
        @thread_memberships = {}
        if @chat_message.in_thread?
          return if !@chat_message.thread

          @thread_memberships =
            @chat_message
              .thread
              .user_chat_thread_memberships
              .where(user_id: user_ids)
              .index_by(&:user_id)
        end
        screener = ::UserCommScreener.new(acting_user: @creator, target_user_ids: user_ids)

        if @is_direct_message_channel
          screener.allowing_actor_communication.each do |user_id|
            send_notifications(members.find { |member| member.user_id == user_id })
          end
        else
          members.each do |member|
            next if screener.ignoring_or_muting_actor?(member.user_id)
            send_notifications(member)
          end
        end
      end

      def send_notifications(membership)
        return if membership.muted?

        user = membership.user
        return unless user.guardian.can_join_chat_channel?(@chat_channel)

        thread_membership = @thread_memberships[user.id]
        return if thread_membership&.muted? && !@chat_message.channel_stream?
        return if already_read?(membership, thread_membership)
        if @chat_message.in_thread? && !user.guardian.can_see_chat_thread?(@chat_message.thread)
          return
        end

        translation_key =
          (
            if @is_direct_message_channel
              if @chat_channel.direct_message_group?
                "discourse_push_notifications.popup.new_chat_message"
              else
                "discourse_push_notifications.popup.new_direct_chat_message"
              end
            else
              "discourse_push_notifications.popup.new_chat_message"
            end
          )

        translation_args = { username: @creator.username }
        translation_args[:channel] = @chat_channel.title(user) unless @is_direct_message_channel &&
          !@chat_channel.direct_message_group?
        translation_args =
          DiscoursePluginRegistry.apply_modifier(
            :chat_notification_translation_args,
            translation_args,
          )

        translated_title =
          I18n.with_locale(user.effective_locale) { I18n.t(translation_key, translation_args) }

        payload = {
          username: @creator.username,
          notification_type: ::Notification.types[:chat_message],
          chat_message_id: @chat_message.id,
          post_url: @chat_message.url,
          translated_title: translated_title,
          tag: ::Chat::Notifier.push_notification_tag(:message, @chat_channel.id),
          excerpt: @chat_message.push_notification_excerpt,
          channel_id: @chat_channel.id,
          is_direct_message_channel: @is_direct_message_channel,
        }.merge(::Chat::Notifier.push_notification_reply_action(@chat_message, user))

        create_watched_thread_notification(thread_membership) if thread_membership&.watching?

        if membership.notifications_always?
          send_notification =
            DiscoursePluginRegistry.push_notification_filters.all? do |filter|
              filter.call(user, payload)
            end
          if send_notification
            ::MessageBus.publish(
              "/chat/notification-alert/#{user.id}",
              payload,
              user_ids: [user.id],
            )
          end

          ::PostAlerter.push_notification(user, payload)
        end
      end

      private

      def already_read?(membership, thread_membership)
        if @chat_message.thread_reply? && thread_membership
          if ::Chat::Notifier.user_has_seen_message?(thread_membership, @chat_message.id)
            return true
          end

          # Broadcast replies can also be read in the channel.
          return false unless @chat_message.channel_stream?
        end

        ::Chat::Notifier.user_has_seen_message?(membership, @chat_message.id)
      end

      def create_watched_thread_notification(thread_membership)
        thread = @chat_message.thread

        ::Chat::Message.transaction do
          original_message =
            ::Chat::Message.lock("FOR SHARE").find_by(id: thread.original_message_id)
          next if original_message.nil?

          data = {
            username: @creator.username,
            chat_message_id: @chat_message.id,
            chat_channel_id: @chat_channel.id,
            chat_thread_id: @chat_message.thread_id,
            last_read_message_id: thread_membership&.last_read_message_id,
            description: thread.title.presence || original_message.message,
            user_ids: [@chat_message.user_id],
          }

          Notification.consolidate_or_create!(
            notification_type: ::Notification.types[:chat_watched_thread],
            user_id: thread_membership.user_id,
            data: data.to_json,
          )
        end
      end
    end
  end
end
