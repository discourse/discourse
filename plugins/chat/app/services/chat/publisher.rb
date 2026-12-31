# frozen_string_literal: true

module Chat
  module Publisher
    def self.new_messages_message_bus_channel(chat_channel_id)
      "#{root_message_bus_channel(chat_channel_id)}/new-messages"
    end

    def self.root_message_bus_channel(chat_channel_id)
      "/chat/#{chat_channel_id}"
    end

    def self.thread_message_bus_channel(chat_channel_id, thread_id)
      "#{root_message_bus_channel(chat_channel_id)}/thread/#{thread_id}"
    end

    def self.calculate_publish_targets(channel, message)
      return [root_message_bus_channel(channel.id)] if !allow_publish_to_thread?(channel, message)

      if message.thread_om?
        [
          root_message_bus_channel(channel.id),
          thread_message_bus_channel(channel.id, message.thread_id),
        ]
      elsif message.thread_reply?
        targets = [thread_message_bus_channel(channel.id, message.thread_id)]
        targets.unshift(root_message_bus_channel(channel.id)) if message.broadcasted?
        targets
      else
        [root_message_bus_channel(channel.id)]
      end
    end

    def self.allow_publish_to_thread?(channel, message)
      channel.threading_enabled || message.thread&.force
    end

    def self.thread_visible_to_channel?(message)
      return true if !message.thread_id
      return false if !message.thread

      visible = thread_visible_to_channel_for_thread?(message.thread)
      if message.thread.channel
        message.association(:chat_channel).target = message.thread.channel
      else
        message.association(:chat_channel).reset
      end
      visible
    end

    def self.publish_new!(chat_channel, chat_message, staged_id)
      publish_message_update!(chat_channel, chat_message, :sent, staged_id: staged_id)

      return if !thread_visible_to_channel?(chat_message)

      publish_channel = chat_message.thread&.channel || chat_channel

      if !chat_message.thread_reply? || chat_message.broadcasted? ||
           !allow_publish_to_thread?(publish_channel, chat_message)
        publish_new_message_indicator(publish_channel, chat_message)
      end

      if chat_message.thread_reply? && allow_publish_to_thread?(publish_channel, chat_message)
        MessageBus.publish(
          new_messages_message_bus_channel(publish_channel.id),
          {
            type: "thread",
            channel_id: publish_channel.id,
            thread_id: chat_message.thread_id,
            force_thread: chat_message.thread&.force,
            message: serialize_message_for_unread_tracking(chat_message),
          },
          permissions(publish_channel),
        )

        publish_thread_original_message_metadata!(chat_message.thread)
      end
    end

    # Drives channel-level unread badges for messages visible in the channel stream.
    def self.publish_new_message_indicator(chat_channel, chat_message)
      return if !thread_visible_to_channel?(chat_message)

      MessageBus.publish(
        new_messages_message_bus_channel(chat_channel.id),
        {
          type: "channel",
          channel_id: chat_channel.id,
          thread_id: chat_message.thread_id,
          message: serialize_message_for_unread_tracking(chat_message),
        },
        permissions(chat_channel),
      )
    end

    def self.publish_thread_original_message_metadata!(thread)
      # The preview carries reply content to the whole channel audience, which
      # must not see it once the thread is hidden.
      return if !thread_visible_to_channel_for_thread?(thread)

      preview =
        ::Chat::ThreadPreviewSerializer.new(
          thread,
          participants: ::Chat::ThreadParticipantQuery.call(thread_ids: [thread.id])[thread.id],
          root: false,
        ).as_json
      publish_to_channel!(
        thread.channel,
        {
          type: :update_thread_original_message,
          original_message_id: thread.original_message_id,
          thread_id: thread.id,
          channel_id: thread.channel.id,
          preview: preview.as_json,
        },
      )
    end

    def self.publish_thread_created!(chat_channel, chat_message, thread_id)
      return if !thread_visible_to_channel?(chat_message)

      publish_to_channel!(
        chat_channel,
        serialize_message_with_type(chat_message, :thread_created, { thread_id: thread_id }),
      )
    end

    def self.user_has_threads_message_bus_channel(user_id)
      "/chat/user-has-threads/#{user_id}"
    end

    def self.publish_user_has_threads!(user)
      MessageBus.publish(
        user_has_threads_message_bus_channel(user.id),
        { has_threads: true },
        user_ids: [user.id],
      )
    end

    def self.user_channel_mute_message_bus_channel(user_id)
      "/chat/user-channel-mute/#{user_id}"
    end

    def self.publish_user_channel_mute!(membership)
      MessageBus.publish(
        user_channel_mute_message_bus_channel(membership.user_id),
        {
          channel_id: membership.chat_channel_id,
          muted: membership.muted,
          muted_until: membership.muted_until,
        },
        user_ids: [membership.user_id],
      )
    end

    def self.publish_processed!(chat_message)
      chat_channel = chat_message.chat_channel
      publish_message_update!(chat_channel, chat_message, :processed)
    end

    def self.publish_edit!(chat_channel, chat_message)
      publish_message_update!(chat_channel, chat_message, :edit)
    end

    def self.publish_refresh!(chat_channel, chat_message)
      publish_message_update!(chat_channel, chat_message, :refresh)
    end

    def self.publish_message_update!(channel, message, type, targets: nil, **attributes)
      visible_to_channel = thread_visible_to_channel?(message)
      publish_channel = message.thread&.channel || channel
      targets ||= calculate_publish_targets(publish_channel, message)

      if visible_to_channel
        payload = serialize_message_with_type(message, type, attributes)
        publish_to_targets!(targets, publish_channel, payload)
        return
      end

      thread_target = thread_message_bus_channel(publish_channel.id, message.thread_id)
      unless targets.include?(thread_target) && message.thread&.channel &&
               message.thread.original_message
        return
      end

      user_ids = channel_moderator_ids(publish_channel)
      return if user_ids.empty?

      payload = serialize_message_with_type(message, type, attributes)
      publish_to_targets!(
        [thread_target],
        publish_channel,
        payload,
        permissions: {
          user_ids: user_ids,
        },
      )
    end

    def self.thread_visible_to_channel_for_thread?(thread)
      thread.association(:channel).reset
      thread.association(:original_message).reset
      Chat::Message.uncached { anonymous_guardian.can_see_chat_thread?(thread) }
    end
    private_class_method :thread_visible_to_channel_for_thread?

    def self.channel_moderator_ids(channel)
      candidates = User.staff
      if channel.direct_message_channel?
        candidates = candidates.where(id: channel.allowed_user_ids)
      elsif channel.category_channel? && SiteSetting.enable_category_group_moderation
        members = GroupUser.where(group_id: channel.chatable.moderating_group_ids)
        candidates = candidates.or(User.where(id: members.select(:user_id)))
      end

      candidates.real.filter_map { |user| user.id if user.guardian.can_join_chat_channel?(channel) }
    end
    private_class_method :channel_moderator_ids

    def self.publish_reaction!(chat_channel, chat_message, action, user, emoji)
      payload = {
        action: action,
        user: BasicUserSerializer.new(user, root: false).as_json,
        emoji: emoji,
        type: :reaction,
        chat_message_id: chat_message.id,
      }
      visible_to_channel = thread_visible_to_channel?(chat_message)
      publish_channel = chat_message.thread&.channel || chat_channel
      if visible_to_channel
        message_bus_targets = calculate_publish_targets(publish_channel, chat_message)
        publish_to_targets!(message_bus_targets, publish_channel, payload)
        return
      end

      return unless chat_message.thread&.channel && chat_message.thread.original_message

      user_ids = channel_moderator_ids(publish_channel)
      return if user_ids.empty?

      publish_to_targets!(
        [thread_message_bus_channel(publish_channel.id, chat_message.thread_id)],
        publish_channel,
        payload,
        permissions: {
          user_ids: user_ids,
        },
      )
    end

    def self.publish_presence!(chat_channel, user, typ)
      raise NotImplementedError
    end

    def self.publish_delete!(chat_channel, chat_message)
      # A broadcasted reply lives in both streams; each recomputes its own latest.
      if chat_message.broadcasted?
        if allow_publish_to_thread?(chat_channel, chat_message)
          publish_to_targets!(
            [thread_message_bus_channel(chat_channel.id, chat_message.thread_id)],
            chat_channel,
            delete_payload(
              chat_message,
              chat_message.thread.latest_not_deleted_message_id(anchor_message_id: chat_message.id),
            ),
          )
        end
        publish_to_channel!(
          chat_channel,
          delete_payload(
            chat_message,
            chat_channel.latest_not_deleted_message_id(anchor_message_id: chat_message.id),
          ),
        )
        return
      end

      message_bus_targets = calculate_publish_targets(chat_channel, chat_message)

      latest_not_deleted_message_id =
        if chat_message.thread_reply? && chat_channel.threading_enabled
          chat_message.thread.latest_not_deleted_message_id(anchor_message_id: chat_message.id)
        else
          chat_channel.latest_not_deleted_message_id(anchor_message_id: chat_message.id)
        end
      publish_to_targets!(
        message_bus_targets,
        chat_channel,
        delete_payload(chat_message, latest_not_deleted_message_id),
      )
    end

    def self.delete_payload(chat_message, latest_not_deleted_message_id)
      {
        type: "delete",
        deleted_id: chat_message.id,
        deleted_at: chat_message.deleted_at,
        deleted_by_id: chat_message.deleted_by_id,
        latest_not_deleted_message_id: latest_not_deleted_message_id,
      }
    end

    def self.publish_bulk_delete!(chat_channel, deleted_message_ids)
      channel_permissions = permissions(chat_channel)
      broadcasted_ids =
        Chat::Message.with_deleted.where(id: deleted_message_ids, broadcasted: true).pluck(:id)
      Chat::Thread
        .grouped_messages(message_ids: deleted_message_ids)
        .each do |group|
          MessageBus.publish(
            thread_message_bus_channel(chat_channel.id, group.thread_id),
            {
              type: :bulk_delete,
              deleted_ids: group.thread_message_ids,
              deleted_at: Time.zone.now,
            },
            channel_permissions,
          )

          # Don't need to publish to the main channel if the messages deleted
          # were a part of the thread (except the original message ID, since
          # that shows in the main channel, and broadcasted replies, which
          # also show in the main channel).
          deleted_message_ids =
            deleted_message_ids -
              ((group.thread_message_ids - [group.original_message_id]) - broadcasted_ids)
        end

      return if deleted_message_ids.empty?

      publish_to_channel!(
        chat_channel,
        { type: :bulk_delete, deleted_ids: deleted_message_ids, deleted_at: Time.zone.now },
      )
    end

    def self.publish_restore!(chat_channel, chat_message)
      publish_message_update!(chat_channel, chat_message, :restore)
    end

    def self.publish_flag!(chat_message, user, reviewable, score)
      message_bus_targets = calculate_publish_targets(chat_message.chat_channel, chat_message)

      # Publish to user who created flag
      publish_to_targets!(
        message_bus_targets,
        chat_message.chat_channel,
        {
          type: :self_flagged,
          user_flag_status: score.status_for_database,
          chat_message_id: chat_message.id,
        },
        permissions: {
          user_ids: [user.id],
        },
      )

      # Publish flag with link to reviewable to staff
      publish_to_targets!(
        message_bus_targets,
        chat_message.chat_channel,
        { type: :flag, chat_message_id: chat_message.id, reviewable_id: reviewable.id },
        permissions: {
          group_ids: [Group::AUTO_GROUPS[:staff]],
        },
      )
    end

    def self.publish_to_channel!(channel, payload)
      MessageBus.publish(
        root_message_bus_channel(channel.id),
        payload.as_json,
        permissions(channel),
      )
    end

    def self.publish_to_targets!(targets, channel, payload, permissions: nil)
      targets.each do |message_bus_channel|
        MessageBus.publish(
          message_bus_channel,
          payload.as_json,
          permissions || permissions(channel),
        )
      end
    end

    def self.serialize_message_with_type(chat_message, type, options = {})
      Chat::MessageSerializer
        .new(chat_message, { scope: anonymous_guardian, root: :chat_message })
        .as_json
        .merge(type: type)
        .merge(options)
    end

    def self.user_tracking_state_message_bus_channel(user_id)
      "/chat/user-tracking-state/#{user_id}"
    end

    def self.publish_user_tracking_state!(user, channel, message)
      data = {
        channel_id: channel.id,
        last_read_message_id: message.id,
        thread_id: message.thread_id,
      }

      channel_tracking_data =
        Chat::TrackingStateReportQuery.call(
          guardian: user.guardian,
          channel_ids: [channel.id],
          include_missing_memberships: true,
        ).find_channel(channel.id)

      data.merge!(channel_tracking_data)

      # Need the thread unread overview if channel has threading enabled
      # and a message is sent in the thread. We also need to pass the actual
      # thread tracking state.
      if channel.threading_enabled && message.thread_reply?
        data[:unread_thread_overview] = ::Chat::TrackingStateReportQuery.call(
          guardian: user.guardian,
          channel_ids: [channel.id],
          include_channels: false,
          include_threads: true,
          include_read: false,
          include_last_reply_details: true,
        ).find_channel_thread_overviews(channel.id)

        data[:thread_tracking] = ::Chat::TrackingStateReportQuery.call(
          guardian: user.guardian,
          thread_ids: [message.thread_id],
          include_threads: true,
          include_missing_memberships: true,
        ).find_thread(message.thread_id)
      end

      MessageBus.publish(
        user_tracking_state_message_bus_channel(user.id),
        data.as_json,
        user_ids: [user.id],
      )
    end

    def self.bulk_user_tracking_state_message_bus_channel(user_id)
      "/chat/bulk-user-tracking-state/#{user_id}"
    end

    def self.publish_bulk_user_tracking_state!(user, channel_last_read_map)
      tracking_data =
        Chat::TrackingState.call(
          guardian: Guardian.new(user),
          params: {
            channel_ids: channel_last_read_map.keys,
            include_missing_memberships: true,
          },
        )
      if tracking_data.failure?
        raise StandardError,
              "Tracking service failed when trying to publish bulk tracking state:\n\n#{tracking_data.inspect_steps}"
      end

      channel_last_read_map.each do |key, value|
        channel_last_read_map[key] = value.merge(tracking_data.report.find_channel(key))
      end

      MessageBus.publish(
        bulk_user_tracking_state_message_bus_channel(user.id),
        channel_last_read_map.as_json,
        user_ids: [user.id],
      )
    end

    def self.new_mentions_message_bus_channel(chat_channel_id)
      "/chat/#{chat_channel_id}/new-mentions"
    end

    def self.kick_users_message_bus_channel(chat_channel_id)
      "/chat/#{chat_channel_id}/kick"
    end

    def self.publish_new_mention(user_id, chat_channel_id, chat_message_id)
      MessageBus.publish(
        new_mentions_message_bus_channel(chat_channel_id),
        { message_id: chat_message_id, channel_id: chat_channel_id }.as_json,
        user_ids: [user_id],
      )
    end

    NEW_CHANNEL_MESSAGE_BUS_CHANNEL = "/chat/new-channel"

    def self.publish_new_channel(chat_channel, user_ids)
      Chat::UserChatChannelMembership
        .includes(:user)
        .where(chat_channel: chat_channel, user_id: user_ids)
        .find_in_batches do |memberships|
          memberships.each do |membership|
            serialized_channel =
              Chat::ChannelSerializer.new(
                chat_channel,
                scope: membership.user.guardian, # We need a guardian here for direct messages
                root: :channel,
                membership: membership,
              ).as_json

            MessageBus.publish(
              NEW_CHANNEL_MESSAGE_BUS_CHANNEL,
              serialized_channel,
              user_ids: [membership.user.id],
            )
          end
        end
    end

    def self.publish_kick_users(channel_id, user_ids)
      MessageBus.publish(
        kick_users_message_bus_channel(channel_id),
        { channel_id: channel_id },
        user_ids: user_ids,
      )
    end

    CHANNEL_EDITS_MESSAGE_BUS_CHANNEL = "/chat/channel-edits"

    def self.publish_chat_channel_edit(chat_channel, acting_user)
      MessageBus.publish(
        CHANNEL_EDITS_MESSAGE_BUS_CHANNEL,
        {
          chat_channel_id: chat_channel.id,
          name: chat_channel.title(acting_user),
          description: chat_channel.description,
          slug: chat_channel.slug,
        },
        permissions(chat_channel),
      )
    end

    CHANNEL_STATUS_MESSAGE_BUS_CHANNEL = "/chat/channel-status"

    def self.publish_channel_status(chat_channel)
      MessageBus.publish(
        CHANNEL_STATUS_MESSAGE_BUS_CHANNEL,
        { chat_channel_id: chat_channel.id, status: chat_channel.status },
        permissions(chat_channel),
      )
    end

    CHANNEL_METADATA_MESSAGE_BUS_CHANNEL = "/chat/channel-metadata"

    def self.publish_chat_channel_metadata(chat_channel)
      MessageBus.publish(
        CHANNEL_METADATA_MESSAGE_BUS_CHANNEL,
        { chat_channel_id: chat_channel.id, memberships_count: chat_channel.user_count },
        permissions(chat_channel),
      )
    end

    CHANNEL_ARCHIVE_STATUS_MESSAGE_BUS_CHANNEL = "/chat/channel-archive-status"

    def self.publish_archive_status(
      chat_channel,
      archive_status:,
      archived_messages:,
      archive_topic_id:,
      total_messages:
    )
      MessageBus.publish(
        CHANNEL_ARCHIVE_STATUS_MESSAGE_BUS_CHANNEL,
        {
          chat_channel_id: chat_channel.id,
          archive_failed: archive_status == :failed,
          archive_completed: archive_status == :success,
          archived_messages: archived_messages,
          total_messages: total_messages,
          archive_topic_id: archive_topic_id,
        },
        permissions(chat_channel),
      )
    end

    def self.publish_pin!(chat_channel, chat_message, pin)
      publish_to_channel!(
        chat_channel,
        {
          type: :pin,
          chat_message_id: chat_message.id,
          pinned_at: pin.created_at.iso8601(3),
          pinned_by_id: pin.pinned_by_id,
          # authoritative count so clients assign instead of incrementing,
          # keeping them correct even if events are replayed or double-handled
          pinned_message_count: chat_channel.pinned_messages.count,
        },
      )
    end

    def self.publish_unpin!(chat_channel, chat_message, unpinned_by)
      publish_to_channel!(
        chat_channel,
        {
          type: :unpin,
          chat_message_id: chat_message.id,
          unpinned_by_id: unpinned_by.id,
          pinned_message_count: chat_channel.pinned_messages.count,
        },
      )
    end

    def self.publish_notice(user_id:, channel_id:, text_content: nil, type: nil, data: nil)
      # Notices are either plain text sent to the client, or a "type" with data. The
      # client will then translate that type and data into a front-end component.
      if text_content.blank? && type.blank? && data.blank?
        raise "Cannot publish notice without text content or a type"
      end
      payload = { type: "notice", channel_id: channel_id }
      if text_content
        payload[:text_content] = text_content
      else
        payload[:notice_type] = type
        payload[:data] = data
      end

      MessageBus.publish("/chat/#{channel_id}", payload, user_ids: [user_id])
    end

    private

    def self.serialize_message_for_unread_tracking(chat_message)
      Chat::MessageSerializer
        .new(chat_message, { scope: anonymous_guardian, root: false })
        .as_json
        .merge(created_at: chat_message.created_at.iso8601(3))
    end
    private_class_method :serialize_message_for_unread_tracking

    def self.permissions(channel)
      if channel.category_channel? && channel.read_restricted?
        group_ids =
          channel.allowed_group_ids.map do |group_id|
            Chat.restricted_category_message_bus_audience_id(group_id)
          end
        return { group_ids:, user_ids: channel.allowed_user_ids.presence }.compact
      end

      group_ids = channel.allowed_group_ids.presence
      if group_ids.blank? && channel.category_channel? && !channel.read_restricted?
        return {} if Chat.anonymous_public_channel_access_allowed?

        group_ids = Chat.message_bus_allowed_group_ids
      end

      { user_ids: channel.allowed_user_ids.presence, group_ids: group_ids }.compact
    end

    def self.anonymous_guardian
      Guardian.new(nil)
    end
  end
end
