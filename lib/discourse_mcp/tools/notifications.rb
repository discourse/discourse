# frozen_string_literal: true

module DiscourseMcp
  module Tools
    class ListNotifications
      REQUIRED_SCOPES = [Scopes::CONTENT_READ].freeze
      # Chat content is delegated separately from forum content; this notification
      # type embeds the watched thread's root message text.
      CHAT_READ_SCOPE = "chat:read"
      CHAT_NOTIFICATION_TYPES = %i[chat_watched_thread].freeze
      OUTPUT_SCHEMA = OutputSchema.object(notifications: OutputSchema::OBJECT_ARRAY)

      def self.call(arguments:, request_context:)
        limit = arguments.fetch("limit", 50).to_i.clamp(1, 100)
        private_messages_scoped = request_context.has_scopes?(Scopes::PRIVATE_MESSAGES_READ)
        notifications =
          Notification
            .where(user_id: request_context.user_id)
            .visible
            .includes(:topic)
            .order(id: :desc)
        notifications = filter_chat_notifications_by_scope(notifications, request_context)
        if !private_messages_scoped
          notifications =
            notifications
              .where.not(notification_type: Notification.types[:group_message_summary])
              .left_joins(:topic)
              .where("topics.id IS NULL OR topics.archetype <> ?", Archetype.private_message)
              .where(<<~SQL, Archetype.private_message)
                notifications.topic_id IS NOT NULL
                OR notifications.data::json ->> 'original_post_id' IS NULL
                OR EXISTS (
                  SELECT 1
                  FROM posts
                  JOIN topics post_topics ON post_topics.id = posts.topic_id
                  WHERE posts.id = (notifications.data::json ->> 'original_post_id')::bigint
                    AND post_topics.archetype <> ?
                )
              SQL
        end
        notifications =
          Notification.filter_inaccessible_topic_notifications(
            request_context.guardian,
            notifications.limit(limit),
          )
        notifications =
          Notification.filter_inaccessible_reviewable_notifications(
            request_context.guardian,
            notifications,
          )
        notifications = filter_reviewable_mentions_by_scope(notifications, request_context)
        notifications = Notification.filter_disabled_badge_notifications(notifications)
        notifications = Notification.populate_acting_user(notifications)
        serialized =
          notifications.map do |notification|
            NotificationSerializer.new(
              notification,
              scope: request_context.guardian,
              root: false,
            ).as_json
          end
        rebase_topic_titles(serialized, request_context) unless private_messages_scoped
        ToolHelpers.text_and_structured(notifications: serialized)
      end

      def self.rebase_topic_titles(notifications, request_context)
        rows =
          notifications.select do |notification|
            notification[:topic_id].nil? && notification[:data].key?("topic_title")
          end
        posts =
          Post
            .includes(topic: :category)
            .where(id: rows.map { |notification| notification[:data][:original_post_id] })
            .index_by(&:id)

        rows.each do |notification|
          data = notification[:data]
          topic = posts[data[:original_post_id].to_i]&.topic
          data.delete("topic_title")
          if topic && !topic.private_message? && request_context.guardian.can_see?(topic)
            data["topic_title"] = topic.title
          end
        end
      end
      private_class_method :rebase_topic_titles

      # Applied to the relation so chat notifications never consume the caller's
      # page, and later pages cannot reveal them either.
      def self.filter_chat_notifications_by_scope(notifications, request_context)
        return notifications if request_context.has_scopes?(CHAT_READ_SCOPE)

        notifications.where.not(
          notification_type: CHAT_NOTIFICATION_TYPES.map { |type| Notification.types[type] },
        )
      end
      private_class_method :filter_chat_notifications_by_scope

      # Reviewable mentions carry no topic, so the PM gate above never sees them;
      # hold them to the scopes the moderation tools require instead.
      def self.filter_reviewable_mentions_by_scope(notifications, request_context)
        reviewable_ids =
          notifications
            .select(&:reviewable_mention?)
            .map { |notification| notification.data_hash[:reviewable_id].to_i }
            .uniq
        return notifications if reviewable_ids.empty?

        allowed_ids =
          if request_context.has_scopes?(Scopes::MODERATION_READ)
            topic_id_by_reviewable_id =
              Reviewable.where(id: reviewable_ids).pluck(:id, :topic_id).to_h
            private_message_topic_ids =
              if request_context.has_scopes?(Scopes::PRIVATE_MESSAGES_READ)
                []
              else
                # Unscoped so trashed private messages stay hidden too.
                Topic
                  .unscoped
                  .where(
                    id: topic_id_by_reviewable_id.values.compact,
                    archetype: Archetype.private_message,
                  )
                  .pluck(:id)
              end
            topic_id_by_reviewable_id
              .reject { |_, topic_id| private_message_topic_ids.include?(topic_id) }
              .keys
              .to_set
          else
            Set.new
          end

        notifications.reject do |notification|
          notification.reviewable_mention? &&
            !allowed_ids.include?(notification.data_hash[:reviewable_id].to_i)
        end
      end
      private_class_method :filter_reviewable_mentions_by_scope
    end
  end
end
