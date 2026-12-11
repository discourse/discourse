# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class SaveDraft < RequesterOwnedWriteTool
        ACTIONS = %w[createTopic reply edit privateMessage].freeze

        def self.name
          "discourse_save_draft"
        end

        def self.translation_key
          "save_draft"
        end

        def self.accepted_options
          [option(:include_private_messages, type: :boolean)]
        end

        def self.signature
          signature_with_schema(
            description: "Save a composing draft owned by the requesting user.",
            parameters: [
              { name: "draft_key", description: "Exact draft key", type: "string", required: true },
              { name: "reply", description: "Draft content", type: "string", required: true },
              { name: "title", description: "Draft topic title", type: "string" },
              { name: "category_id", description: "Draft category ID", type: "integer" },
              { name: "tags", description: "Draft tag names", type: "array", item_type: "string" },
              {
                name: "sequence",
                description: "Draft sequence, starting at zero",
                type: "integer",
              },
              { name: "action", description: "Composer action", type: "string", enum: ACTIONS },
            ],
          )
        end

        def invoke
          guardian = requester_guardian!
          values = parameters.compact
          validate_arguments!(values)
          draft_key = values[:draft_key]
          sequence =
            Draft.write(
              guardian:,
              key: draft_key,
              reply: values[:reply],
              title: values[:title],
              category_id: (integer_parameter!(:category_id) if values.key?(:category_id)),
              tags: values[:tags],
              action: values[:action],
              sequence: values.fetch(:sequence, 0),
              include_private_messages: options[:include_private_messages] == true,
              requester_only: true,
            )
          { draft_key:, sequence:, saved: true }
        rescue Draft::PrivateMessageNotAllowed
          error_response(I18n.t("discourse_ai.ai_bot.forum_write.private_draft_disabled"))
        rescue Draft::TopicNotFound
          error_response(I18n.t("mcp.errors.topic_not_found"))
        rescue Draft::LimitExceeded
          error_response(I18n.t("draft.too_many_drafts.title"))
        rescue Draft::ContentTooLong
          error_response(I18n.t("mcp.errors.draft_too_long"))
        rescue Draft::OutOfSequence
          error_response(I18n.t("mcp.errors.draft_sequence_conflict"))
        rescue Discourse::InvalidAccess
          private_write_error
        rescue Discourse::InvalidParameters
          error_response(I18n.t("discourse_ai.ai_bot.forum_write.invalid_draft"))
        end

        private

        def validate_arguments!(values)
          reply = values[:reply]
          unless reply.is_a?(String) && reply.length.between?(1, 50_000)
            raise Discourse::InvalidParameters
          end
          if (title = values[:title]) && !(title.is_a?(String) && title.length.between?(1, 300))
            raise Discourse::InvalidParameters
          end
          if values.key?(:tags)
            tags = values[:tags]
            unless tags.is_a?(Array) && tags.length <= 10 &&
                     tags.all? { |tag| tag.is_a?(String) && tag.length.between?(1, 100) }
              raise Discourse::InvalidParameters
            end
          end
          if values.key?(:action) && ACTIONS.exclude?(values[:action])
            raise Discourse::InvalidParameters
          end
        end
      end
    end
  end
end
