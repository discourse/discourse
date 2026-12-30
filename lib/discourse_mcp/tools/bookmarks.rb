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
        ToolHelpers.text_and_structured(
          list!(
            arguments,
            guardian: request_context.guardian,
            private_messages: request_context.has_scopes?(Scopes::PRIVATE_MESSAGES_READ),
          ),
        )
      end

      def self.list!(arguments, guardian:, private_messages:)
        bookmarks = Bookmark.where(user_id: guardian.user.id)
        if !private_messages
          private_topic_ids =
            Topic.with_deleted.where(archetype: Archetype.private_message).select(:id)
          bookmarks =
            bookmarks
              .where.not(bookmarkable_type: "Topic", bookmarkable_id: private_topic_ids)
              .where.not(
                bookmarkable_type: "Post",
                bookmarkable_id: Post.with_deleted.where(topic_id: private_topic_ids).select(:id),
              )
        end
        bookmarks =
          bookmarks
            .includes(:bookmarkable)
            .order(updated_at: :desc)
            .limit(arguments.fetch("limit", 50).to_i.clamp(1, 100))
        values =
          bookmarks.filter_map do |bookmark|
            bookmarkable = bookmark.bookmarkable
            next if bookmarkable.blank? || !guardian.can_see?(bookmarkable)
            {
              id: bookmark.id,
              name: bookmark.name,
              reminder_at: bookmark.reminder_at&.iso8601,
              bookmarkable_type: bookmark.bookmarkable_type,
              bookmarkable_id: bookmark.bookmarkable_id,
            }
          end
        { bookmarks: values }
      end
    end
  end
end
