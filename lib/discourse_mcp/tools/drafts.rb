# frozen_string_literal: true

module DiscourseMcp
  module Tools
    class GetDraft
      REQUIRED_SCOPES = [Scopes::DRAFTS_READ].freeze
      INPUT_SCHEMA =
        SchemaDefinition.object(
          required: %w[draft_key],
          draft_key: SchemaDefinition.string(min_length: 1, max_length: 40),
          sequence: SchemaDefinition.integer(minimum: 0),
        )
      OUTPUT_SCHEMA =
        SchemaDefinition.object(
          optional: %w[sequence data],
          draft_key: SchemaDefinition.string,
          sequence: SchemaDefinition.integer,
          found: SchemaDefinition::BOOLEAN,
          data: SchemaDefinition::OBJECT,
        )

      def self.call(arguments:, request_context:)
        draft_key = arguments.fetch("draft_key")
        result =
          Draft.read(
            guardian: request_context.guardian,
            key: draft_key,
            sequence: arguments["sequence"],
            include_private_messages: request_context.has_scopes?(Scopes::PRIVATE_MESSAGES_READ),
          )
        return ToolHelpers.text_and_structured(draft_key:, found: false) unless result

        parsed = result.data
        ToolHelpers.text_and_structured(
          draft_key:,
          sequence: result.sequence,
          found: true,
          data: {
            title: parsed["title"],
            reply: parsed["reply"],
            category_id: parsed["categoryId"],
            tags: parsed["tags"].is_a?(Array) ? parsed["tags"] : [],
            action: parsed["action"],
          },
        )
      rescue Draft::PrivateMessageNotAllowed
        request_context.ensure_scopes!(Scopes::PRIVATE_MESSAGES_READ)
      rescue Draft::OutOfSequence
        raise DiscourseMcp::ToolError, I18n.t("mcp.errors.draft_sequence_conflict")
      end
    end

    class SaveDraft
      REQUIRED_SCOPES = [Scopes::DRAFTS_WRITE].freeze
      INPUT_SCHEMA =
        SchemaDefinition.object(
          required: %w[draft_key reply],
          draft_key: SchemaDefinition.string(min_length: 1, max_length: 40),
          reply: SchemaDefinition.string(min_length: 1, max_length: 50_000),
          title: SchemaDefinition.string(min_length: 1, max_length: 300),
          category_id: SchemaDefinition.integer(minimum: 1),
          tags:
            SchemaDefinition.array(
              items: SchemaDefinition.string(min_length: 1, max_length: 100),
              max_items: 10,
            ),
          sequence: SchemaDefinition.integer(minimum: 0, default: 0),
          action: SchemaDefinition.string(enum: %w[createTopic reply edit privateMessage]),
        )
      OUTPUT_SCHEMA =
        SchemaDefinition.object(
          draft_key: SchemaDefinition.string,
          sequence: SchemaDefinition.integer,
          saved: SchemaDefinition::BOOLEAN,
        )

      def self.call(arguments:, request_context:)
        draft_key = arguments.fetch("draft_key")
        sequence =
          Draft.write(
            guardian: request_context.guardian,
            key: draft_key,
            reply: arguments.fetch("reply"),
            title: arguments["title"],
            category_id: arguments["category_id"],
            tags: arguments["tags"],
            action: arguments["action"],
            sequence: arguments.fetch("sequence", 0),
            include_private_messages: request_context.has_scopes?(Scopes::PRIVATE_MESSAGES_WRITE),
          )
        ToolHelpers.text_and_structured(draft_key:, sequence:, saved: true)
      rescue Draft::PrivateMessageNotAllowed
        request_context.ensure_scopes!(Scopes::PRIVATE_MESSAGES_WRITE)
      rescue Draft::TopicNotFound
        raise ToolError, I18n.t("mcp.errors.topic_not_found")
      rescue Draft::LimitExceeded
        raise ToolError, I18n.t("draft.too_many_drafts.title")
      rescue Draft::ContentTooLong
        raise ToolError, I18n.t("mcp.errors.draft_too_long")
      rescue Draft::OutOfSequence
        raise DiscourseMcp::ToolError, I18n.t("mcp.errors.draft_sequence_conflict")
      end
    end

    class DeleteDraft
      REQUIRED_SCOPES = [Scopes::DRAFTS_WRITE].freeze
      INPUT_SCHEMA =
        SchemaDefinition.object(
          draft_key: SchemaDefinition.string(min_length: 1, max_length: 40),
          sequence: SchemaDefinition.integer(minimum: 0),
        )
      OUTPUT_SCHEMA =
        SchemaDefinition.object(
          draft_key: SchemaDefinition.string,
          deleted: SchemaDefinition::BOOLEAN,
        )

      def self.call(arguments:, request_context:)
        draft_key = arguments.fetch("draft_key")
        Draft.delete_for_user(
          guardian: request_context.guardian,
          key: draft_key,
          sequence: arguments.fetch("sequence"),
          include_private_messages: request_context.has_scopes?(Scopes::PRIVATE_MESSAGES_WRITE),
        )
        ToolHelpers.text_and_structured(draft_key:, deleted: true)
      rescue Draft::PrivateMessageNotAllowed
        request_context.ensure_scopes!(Scopes::PRIVATE_MESSAGES_WRITE)
      rescue Draft::OutOfSequence
        raise DiscourseMcp::ToolError, I18n.t("mcp.errors.draft_sequence_conflict")
      end
    end
  end
end
