# frozen_string_literal: true

module DiscourseEvents
  module McpTools
    class ListEvents
      REQUIRED_SCOPES = %w[discourse-calendar:read].freeze
      INPUT_SCHEMA =
        DiscourseMcp::SchemaDefinition.object(
          limit: {
            type: "integer",
            minimum: 1,
            maximum: 100,
          },
        ).except(:required)
      OUTPUT_SCHEMA =
        DiscourseMcp::SchemaDefinition.object(
          events: {
            type: "array",
            items:
              DiscourseMcp::SchemaDefinition.object(
                id: DiscourseMcp::SchemaDefinition::INTEGER,
                post_id: DiscourseMcp::SchemaDefinition::INTEGER,
                topic_id: DiscourseMcp::SchemaDefinition::INTEGER,
                name: DiscourseMcp::SchemaDefinition::STRING,
                starts_at: DiscourseMcp::SchemaDefinition::STRING_OR_NULL,
                ends_at: DiscourseMcp::SchemaDefinition::STRING_OR_NULL,
                status: DiscourseMcp::SchemaDefinition::ANY,
              ),
          },
        )

      def self.call(arguments:, request_context:)
        limit = arguments.fetch("limit", 50).to_i.clamp(1, 100)
        events =
          DiscourseEvents::Events::Finder.search(
            request_context.user,
            after: "now",
            include_ongoing: true,
            limit:,
          )
        if !request_context.has_scopes?(DiscourseMcp::Scopes::PRIVATE_MESSAGES_READ)
          events = events.where.not(topics: { archetype: Archetype.private_message })
        end
        events = events.preload(post: :topic)
        values =
          events.map do |event|
            {
              id: event.id,
              post_id: event.post.id,
              topic_id: event.post.topic_id,
              name: event.name,
              starts_at: event.starts_at&.iso8601,
              ends_at: event.ends_at&.iso8601,
              status: event.status,
            }
          end
        DiscourseMcp::ToolHelpers.text_and_structured(events: values)
      end
    end
  end
end
