# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class SetTopicPin < ForumWriteTool
        def self.name
          "discourse_set_topic_pin"
        end

        def self.translation_key
          "set_topic_pin"
        end

        def self.signature
          signature_with_schema(
            description: "Pin a topic in its category, pin it globally, or unpin it.",
            parameters: [
              { name: "topic_id", description: "Topic ID", type: "integer", required: true },
              {
                name: "mode",
                description: "Pinning mode",
                type: "string",
                enum: %w[category global unpin],
                required: true,
              },
            ],
          )
        end

        def validation_error
          super
        rescue Discourse::InvalidParameters
          error_response(I18n.t("discourse_ai.ai_bot.forum_write.invalid_topic_pin"))
        end

        def invoke
          guardian = requester_guardian!
          topic = Topic.find_by(id: integer_parameter!(:topic_id))
          raise Discourse::NotFound unless topic

          TopicStatusUpdater.set_pin(topic:, guardian:, mode: parameters[:mode]) do |current|
            ensure_topic_write_access!(current, guardian)
          end
          {
            topic_id: topic.id,
            pinned: topic.pinned_at.present?,
            pinned_globally: topic.pinned_globally,
            pinned_until: topic.pinned_until&.iso8601,
          }
        rescue Discourse::NotFound
          error_response(I18n.t("mcp.errors.topic_not_found"))
        rescue Discourse::InvalidAccess
          error_response(I18n.t("invalid_access"))
        rescue Discourse::InvalidParameters
          error_response(I18n.t("discourse_ai.ai_bot.forum_write.invalid_topic_pin"))
        end

        private

        def validate_approval_destinations!(guardian)
          topic = super
          TopicStatusUpdater.ensure_can_pin!(topic, guardian:, mode: parameters[:mode])
        end
      end
    end
  end
end
