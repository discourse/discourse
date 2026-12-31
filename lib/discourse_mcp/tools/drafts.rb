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
        user = request_context.user or raise Discourse::InvalidAccess
        ToolHelpers.text_and_structured(
          read!(arguments, user:) { request_context.ensure_scopes!(Scopes::PRIVATE_MESSAGES_READ) },
        )
      end

      # The block runs before a private message draft is returned. It raises to refuse it.
      def self.read!(arguments, user:)
        draft_key = arguments.fetch("draft_key")
        yield if draft_key.start_with?(Draft::NEW_PRIVATE_MESSAGE)
        if (topic_id = ToolHelpers.draft_topic_id(draft_key))
          topic = Topic.with_deleted.find_by(id: topic_id)
          yield if topic&.private_message? && user.guardian.can_see?(topic)
        end

        sequence =
          if arguments.key?("sequence")
            arguments.fetch("sequence")
          else
            DraftSequence.current(user, draft_key)
          end
        draft = Draft.get(user, draft_key, sequence)

        return { draft_key:, found: false } if draft.blank?

        parsed = JSON.parse(draft)
        parsed = {} if !parsed.is_a?(Hash)
        if ToolHelpers.private_message_draft?(
             draft_key,
             action: parsed["action"],
             archetype: parsed["archetypeId"],
           )
          yield
        end

        {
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
        }
      rescue Draft::OutOfSequence
        raise DiscourseMcp::ToolError, I18n.t("mcp.errors.draft_sequence_conflict")
      rescue JSON::ParserError
        {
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
        }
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
        user = request_context.user or raise Discourse::InvalidAccess
        ToolHelpers.text_and_structured(
          save!(arguments, user:) do
            request_context.ensure_scopes!(Scopes::PRIVATE_MESSAGES_WRITE)
          end,
        )
      end

      # The block runs before a private message draft is written. It raises to refuse it.
      def self.save!(
        arguments,
        user:,
        topic_not_found_error: I18n.t("mcp.errors.topic_not_found"),
        require_sequence_to_overwrite: false
      )
        draft_key = arguments.fetch("draft_key")
        action = arguments["action"] || default_action(draft_key)
        stored = Draft.find_by(user_id: user.id, draft_key:)
        if stored.present? &&
             ToolHelpers.private_message_draft?(
               stored.draft_key,
               action: ToolHelpers.draft_action(stored),
               archetype: ToolHelpers.draft_archetype(stored),
             )
          yield
        end
        if (topic_id = ToolHelpers.draft_topic_id(draft_key))
          topic = Topic.find_by(id: topic_id)
          if topic.nil? || !user.guardian.can_see?(topic)
            raise DiscourseMcp::ToolError, topic_not_found_error
          end
        end
        yield if ToolHelpers.private_message_draft?(draft_key, action:)

        if require_sequence_to_overwrite && stored.present? && !arguments.key?("sequence")
          raise DiscourseMcp::ToolError, I18n.t("mcp.errors.draft_sequence_conflict")
        end

        if stored.blank? && Draft.where(user_id: user.id).count >= SiteSetting.max_drafts_per_user
          raise DiscourseMcp::ToolError, I18n.t("draft.too_many_drafts.title")
        end

        data = { reply: arguments.fetch("reply") }
        data[:action] = action if action.present?
        data[:title] = arguments["title"] if arguments.key?("title")
        data[:categoryId] = arguments["category_id"] if arguments.key?("category_id")
        data[:tags] = arguments["tags"] if arguments["tags"].present?

        if (topic_id = ToolHelpers.draft_topic_id(draft_key))
          data[:topic_id] = topic_id
        end

        serialized_data = data.to_json
        if serialized_data.length > SiteSetting.max_draft_length
          raise DiscourseMcp::ToolError, I18n.t("mcp.errors.draft_too_long")
        end

        sequence = Draft.set(user, draft_key, arguments.fetch("sequence", 0), serialized_data)
        { draft_key:, sequence:, saved: true }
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
          draft_key: SchemaDefinition.string(min_length: 1, max_length: 40),
          sequence: SchemaDefinition.integer(minimum: 0),
        )
      OUTPUT_SCHEMA =
        SchemaDefinition.object(
          draft_key: SchemaDefinition.string,
          deleted: SchemaDefinition::BOOLEAN,
        )

      def self.call(arguments:, request_context:)
        user = request_context.user or raise Discourse::InvalidAccess
        ToolHelpers.text_and_structured(
          delete!(arguments, user:) do
            request_context.ensure_scopes!(Scopes::PRIVATE_MESSAGES_WRITE)
          end,
        )
      end

      # The block runs before a private message draft is deleted. It raises to refuse it.
      def self.delete!(arguments, user:)
        draft_key = arguments.fetch("draft_key")
        yield if draft_key.start_with?(Draft::NEW_PRIVATE_MESSAGE)
        stored = Draft.find_by(user_id: user.id, draft_key:)
        if stored.present? &&
             ToolHelpers.private_message_draft?(
               stored.draft_key,
               action: ToolHelpers.draft_action(stored),
               archetype: ToolHelpers.draft_archetype(stored),
             )
          yield
        end
        Draft.clear(user, draft_key, arguments.fetch("sequence"))
        { draft_key:, deleted: true }
      rescue Draft::OutOfSequence
        raise DiscourseMcp::ToolError, I18n.t("mcp.errors.draft_sequence_conflict")
      end
    end
  end
end
