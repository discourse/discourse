# frozen_string_literal: true

module DiscourseMcp
  module Tools
    class GetDraft
      REQUIRED_SCOPES = [Scopes::DRAFTS_READ].freeze
      INPUT_SCHEMA =
        SchemaDefinition.object(
          required: %w[draft_key],
          draft_key: {
            type: "string",
            minLength: 1,
            maxLength: 40,
          },
          sequence: {
            type: "integer",
            minimum: 0,
          },
        )
      OUTPUT_SCHEMA =
        SchemaDefinition.object(
          optional: %w[sequence data],
          draft_key: SchemaDefinition::STRING,
          sequence: SchemaDefinition::INTEGER,
          found: SchemaDefinition::BOOLEAN,
          data: SchemaDefinition::OBJECT,
        )

      def self.call(arguments:, request_context:)
        user = request_context.user or raise Discourse::InvalidAccess
        draft_key = arguments.fetch("draft_key")
        ToolHelpers.ensure_private_message_draft_scope!(draft_key, request_context, access: :read)

        sequence =
          if arguments.key?("sequence")
            arguments.fetch("sequence")
          else
            DraftSequence.current(user, draft_key)
          end
        draft = Draft.get(user, draft_key, sequence)

        return ToolHelpers.text_and_structured(draft_key:, found: false) if draft.blank?

        parsed = JSON.parse(draft)
        parsed = {} if !parsed.is_a?(Hash)
        ToolHelpers.ensure_private_message_draft_scope!(
          draft_key,
          request_context,
          access: :read,
          action: parsed["action"],
          archetype: parsed["archetypeId"],
        )

        ToolHelpers.text_and_structured(
          draft_key:,
          sequence:,
          found: true,
          data: {
            title: parsed["title"],
            reply: parsed["reply"],
            category_id: parsed["categoryId"],
            tags: parsed["tags"].is_a?(Array) ? parsed["tags"] : [],
            action: parsed["action"],
          },
        )
      rescue Draft::OutOfSequence
        raise DiscourseMcp::ToolError, I18n.t("mcp.errors.draft_sequence_conflict")
      rescue JSON::ParserError
        ToolHelpers.text_and_structured(
          draft_key:,
          sequence:,
          found: true,
          data: {
            title: nil,
            reply: nil,
            category_id: nil,
            tags: [],
            action: nil,
          },
        )
      end
    end

    class SaveDraft
      REQUIRED_SCOPES = [Scopes::DRAFTS_WRITE].freeze
      INPUT_SCHEMA =
        SchemaDefinition.object(
          required: %w[draft_key reply],
          draft_key: {
            type: "string",
            minLength: 1,
            maxLength: 40,
          },
          reply: {
            type: "string",
            minLength: 1,
            maxLength: 50_000,
          },
          title: {
            type: "string",
            minLength: 1,
            maxLength: 300,
          },
          category_id: {
            type: "integer",
            minimum: 1,
          },
          tags: {
            type: "array",
            items: {
              type: "string",
              minLength: 1,
              maxLength: 100,
            },
            maxItems: 10,
          },
          sequence: {
            type: "integer",
            minimum: 0,
            default: 0,
          },
          action: {
            type: "string",
            enum: %w[createTopic reply edit privateMessage],
          },
        )
      OUTPUT_SCHEMA =
        SchemaDefinition.object(
          draft_key: SchemaDefinition::STRING,
          sequence: SchemaDefinition::INTEGER,
          saved: SchemaDefinition::BOOLEAN,
        )

      def self.call(arguments:, request_context:)
        user = request_context.user or raise Discourse::InvalidAccess
        draft_key = arguments.fetch("draft_key")
        action = arguments["action"] || default_action(draft_key)
        ToolHelpers.ensure_private_message_draft_scope!(
          draft_key,
          request_context,
          access: :write,
          action:,
        )
        ToolHelpers.ensure_private_message_stored_draft_scope!(
          Draft.find_by(user_id: user.id, draft_key:),
          request_context,
          access: :write,
        )

        if !Draft.exists?(user_id: user.id, draft_key:) &&
             Draft.where(user_id: user.id).count >= SiteSetting.max_drafts_per_user
          raise DiscourseMcp::ToolError, I18n.t("draft.too_many_drafts.title")
        end

        data = { reply: arguments.fetch("reply") }
        data[:action] = action if action.present?
        data[:title] = arguments["title"] if arguments.key?("title")
        data[:categoryId] = arguments["category_id"] if arguments.key?("category_id")
        data[:tags] = arguments["tags"] if arguments["tags"].present?

        if (match = draft_key.match(/\Atopic_(\d+)\z/))
          data[:topic_id] = match[1].to_i
        end

        serialized_data = data.to_json
        if serialized_data.length > SiteSetting.max_draft_length
          raise DiscourseMcp::ToolError, I18n.t("mcp.errors.draft_too_long")
        end

        sequence = Draft.set(user, draft_key, arguments.fetch("sequence", 0), serialized_data)
        ToolHelpers.text_and_structured(draft_key:, sequence:, saved: true)
      rescue Draft::OutOfSequence
        raise DiscourseMcp::ToolError, I18n.t("mcp.errors.draft_sequence_conflict")
      end

      def self.default_action(draft_key)
        return "createTopic" if draft_key == Draft::NEW_TOPIC
        return "privateMessage" if draft_key == Draft::NEW_PRIVATE_MESSAGE
        "reply" if draft_key.match?(/\Atopic_\d+\z/)
      end
      private_class_method :default_action
    end

    class DeleteDraft
      REQUIRED_SCOPES = [Scopes::DRAFTS_WRITE].freeze
      INPUT_SCHEMA =
        SchemaDefinition.object(
          draft_key: {
            type: "string",
            minLength: 1,
            maxLength: 40,
          },
          sequence: {
            type: "integer",
            minimum: 0,
          },
        )
      OUTPUT_SCHEMA =
        SchemaDefinition.object(
          draft_key: SchemaDefinition::STRING,
          deleted: SchemaDefinition::BOOLEAN,
        )

      def self.call(arguments:, request_context:)
        user = request_context.user or raise Discourse::InvalidAccess
        draft_key = arguments.fetch("draft_key")
        ToolHelpers.ensure_private_message_draft_scope!(draft_key, request_context, access: :write)
        ToolHelpers.ensure_private_message_stored_draft_scope!(
          Draft.find_by(user_id: user.id, draft_key:),
          request_context,
          access: :write,
        )
        Draft.clear(user, draft_key, arguments.fetch("sequence"))
        ToolHelpers.text_and_structured(draft_key:, deleted: true)
      rescue Draft::OutOfSequence
        raise DiscourseMcp::ToolError, I18n.t("mcp.errors.draft_sequence_conflict")
      end
    end
  end
end
