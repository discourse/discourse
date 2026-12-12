# frozen_string_literal: true

module DiscourseMcp
  module Tools
    class ListBookmarks
      REQUIRED_SCOPES = [Scopes::CONTENT_READ].freeze
      INPUT_SCHEMA =
        SchemaDefinition.object(
          required: [],
          limit: SchemaDefinition.integer(minimum: 1, maximum: 100),
        )
      OUTPUT_SCHEMA =
        SchemaDefinition.object(bookmarks: SchemaDefinition.array(items: SchemaDefinition::OBJECT))

      def self.call(arguments:, request_context:)
        bookmarks =
          BookmarkQuery.new(
            user: request_context.user,
            guardian: request_context.guardian,
          ).list_recent(
            limit: arguments.fetch("limit", 50),
            personal_messages:
              request_context.has_scopes?(Scopes::PRIVATE_MESSAGES_READ) ? :visible : :none,
            include_chat: request_context.has_scopes?("chat:read"),
          )
        values =
          bookmarks.map do |bookmark|
            {
              id: bookmark.id,
              name: bookmark.name,
              reminder_at: bookmark.reminder_at&.iso8601,
              bookmarkable_type: bookmark.bookmarkable_type,
              bookmarkable_id: bookmark.bookmarkable_id,
            }
          end
        ToolHelpers.text_and_structured(bookmarks: values)
      end
    end
  end
end
