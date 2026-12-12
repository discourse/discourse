# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class UpdateTopic < ForumWriteTool
        def self.name
          "discourse_update_topic"
        end

        def self.translation_key
          "update_topic"
        end

        def self.signature
          signature_with_schema(
            description:
              "Update topic metadata. Supply the original title or tags to detect concurrent edits.",
            parameters: [
              { name: "topic_id", description: "Topic ID", type: "integer", required: true },
              { name: "title", description: "New topic title", type: "string" },
              { name: "category_id", description: "New category ID", type: "integer" },
              {
                name: "tags",
                description: "Replacement tag names",
                type: "array",
                item_type: "string",
              },
              { name: "featured_link", description: "New featured link", type: "string" },
              { name: "original_title", description: "Title before this edit", type: "string" },
              {
                name: "original_tags",
                description: "Visible tags before this edit",
                type: "array",
                item_type: "string",
              },
            ],
          )
        end

        def validation_error
          super
        rescue Discourse::InvalidParameters
          error_response(I18n.t("discourse_ai.ai_bot.forum_write.invalid_topic_metadata"))
        end

        def invoke
          guardian = requester_guardian!
          arguments = parameters.compact
          validate_arguments!(arguments)
          arguments[:category_id] = integer_parameter!(:category_id, minimum: 0) if arguments.key?(
            :category_id,
          )
          topic = Topic.find_by(id: integer_parameter!(:topic_id))
          if !topic || !guardian.can_see?(topic)
            return error_response(I18n.t("mcp.errors.topic_not_found"))
          end

          original_values = {}
          original_values[:title] = arguments[:original_title] if arguments.key?(:original_title)
          original_values[:tags] = arguments[:original_tags] if arguments.key?(:original_tags)
          tag_guardian = tag_audience_guardian(guardian)
          updated_fields =
            PostRevisor.update_topic_metadata!(
              topic:,
              guardian:,
              attributes: arguments,
              original_values:,
              tag_guardian:,
            ) do |candidate|
              ensure_topic_write_access!(candidate, guardian)
              ensure_tag_change_access!(candidate, arguments, guardian)
              if arguments.key?(:category_id)
                category =
                  Category.secured(guardian).find_by(
                    id: destination_category_id(arguments[:category_id]),
                  )
                ensure_private_write_context!(guardian) if category&.read_restricted?
              end
            end
          visible_tags =
            DiscourseTagging.visible_tag_ids(topic.tags, tag_audience_guardian(guardian))
          {
            success: true,
            topic_id: topic.id,
            updated_fields:,
            topic: {
              id: topic.id,
              title: topic.title,
              slug: topic.slug,
              category_id: topic.category_id,
              destination_category_id: topic.shared_draft&.category_id,
              tags: topic.tags.select { |tag| visible_tags.include?(tag.id) }.map(&:name),
              featured_link: topic.featured_link,
            },
          }
        rescue PostRevisor::TopicMetadataError => error
          message =
            case error.reason
            when :edit_conflict
              I18n.t("edit_conflict")
            when :nothing_to_update
              I18n.t("mcp.errors.topic_update_required")
            when :not_found
              I18n.t("mcp.errors.topic_not_found")
            else
              error.message
            end
          error_response(message)
        rescue Discourse::InvalidAccess
          error_response(I18n.t("invalid_access"))
        rescue Discourse::InvalidParameters
          error_response(I18n.t("discourse_ai.ai_bot.forum_write.invalid_topic_metadata"))
        end

        private

        def validate_approval_destinations!(guardian)
          validate_arguments!(parameters.compact)
          topic = super
          guardian.ensure_can_edit!(topic)
          ensure_tag_change_access!(topic, parameters, guardian)
          return if parameters[:category_id].nil?

          category_id = Discourse::Utils.exact_integer(parameters[:category_id])
          validate_approval_category!(destination_category_id(category_id), guardian)
        end

        def tag_audience_guardian(guardian)
          private_conversation_for?(guardian.user) ? guardian : Guardian.new
        end

        def ensure_tag_change_access!(topic, arguments, guardian)
          return if private_conversation_for?(guardian.user)

          tags = arguments[:tags]
          replacing_tags = valid_tag_names?(tags)
          category_id = Discourse::Utils.exact_integer(arguments[:category_id])
          current_category_id = topic.shared_draft&.category_id || topic.category_id
          moving_topic = category_id && destination_category_id(category_id) != current_category_id
          return unless replacing_tags || moving_topic

          ensure_unrestricted_tags!(
            guardian,
            (tags if replacing_tags),
            existing_tags: topic.tags.to_a,
          )
        end

        def destination_category_id(category_id)
          category_id == 0 ? SiteSetting.uncategorized_category_id : category_id
        end

        def validate_arguments!(arguments)
          %i[tags original_tags].each do |key|
            next unless arguments.key?(key)
            raise Discourse::InvalidParameters unless valid_tag_names?(arguments.fetch(key))
          end
          { title: 300, original_title: 300, featured_link: 2_048 }.each do |key, limit|
            next unless arguments.key?(key)
            value = arguments.fetch(key)
            raise Discourse::InvalidParameters unless value.is_a?(String) && value.length <= limit
            raise Discourse::InvalidParameters if key == :title && value.empty?
          end
        end

        def valid_tag_names?(tags)
          tags.is_a?(Array) && tags.length <= 10 &&
            tags.all? { |tag| tag.is_a?(String) && tag.length.between?(1, 100) }
        end
      end
    end
  end
end
