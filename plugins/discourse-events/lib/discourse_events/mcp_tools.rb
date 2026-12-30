# frozen_string_literal: true

module DiscourseEvents
  module McpTools
    class ListEvents
      REQUIRED_SCOPES = %w[discourse-calendar:read].freeze
      INPUT_SCHEMA =
        DiscourseMcp::SchemaDefinition.object(
          limit: DiscourseMcp::SchemaDefinition.integer(minimum: 1, maximum: 100),
        ).except(:required)
      OUTPUT_SCHEMA =
        DiscourseMcp::SchemaDefinition.object(
          events:
            DiscourseMcp::SchemaDefinition.array(
              items:
                DiscourseMcp::SchemaDefinition.object(
                  id: DiscourseMcp::SchemaDefinition.integer,
                  post_id: DiscourseMcp::SchemaDefinition.integer,
                  topic_id: DiscourseMcp::SchemaDefinition.integer,
                  name: DiscourseMcp::SchemaDefinition.string,
                  starts_at: DiscourseMcp::SchemaDefinition.string(nullable: true),
                  ends_at: DiscourseMcp::SchemaDefinition.string(nullable: true),
                  status: DiscourseMcp::SchemaDefinition::ANY,
                ),
            ),
        )

      def self.call(arguments:, request_context:)
        DiscourseMcp::ToolHelpers.text_and_structured(
          list!(
            arguments,
            guardian: request_context.guardian,
            private_messages:
              request_context.has_scopes?(DiscourseMcp::Scopes::PRIVATE_MESSAGES_READ),
          ),
        )
      end

      def self.list!(arguments, guardian:, private_messages:)
        limit = arguments.fetch("limit", 50).to_i.clamp(1, 100)
        events =
          DiscourseEvents::Events::Finder.search(
            guardian.user,
            after: "now",
            include_ongoing: true,
            limit:,
          )
        if !private_messages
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
        { events: values }
      end
    end
  end
end
