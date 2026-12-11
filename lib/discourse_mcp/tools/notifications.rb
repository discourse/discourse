# frozen_string_literal: true

module DiscourseMcp
  module Tools
    class ListNotifications
      REQUIRED_SCOPES = [Scopes::CONTENT_READ].freeze
      CHAT_READ_SCOPE = "chat:read"
      INPUT_SCHEMA =
        SchemaDefinition.object(
          required: [],
          limit: SchemaDefinition.integer(minimum: 1, maximum: 100),
        )
      OUTPUT_SCHEMA =
        SchemaDefinition.object(
          notifications: SchemaDefinition.array(items: SchemaDefinition::OBJECT),
        )

      def self.call(arguments:, request_context:)
        notifications =
          request_context.guardian.user.notification_feed.recent(
            limit: arguments.fetch("limit", 50),
            include_private_messages: request_context.has_scopes?(Scopes::PRIVATE_MESSAGES_READ),
            chat_notifications:
              request_context.has_scopes?(CHAT_READ_SCOPE) ? :all : :without_thread_content,
            include_moderation: request_context.has_scopes?(Scopes::MODERATION_READ),
          )
        serialized =
          notifications.map do |notification|
            NotificationSerializer.new(
              notification,
              scope: request_context.guardian,
              root: false,
            ).as_json
          end
        ToolHelpers.text_and_structured(notifications: serialized)
      end
    end
  end
end
