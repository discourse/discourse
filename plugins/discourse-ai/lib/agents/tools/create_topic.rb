# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class CreateTopic < ForumWriteTool
        def self.name
          "discourse_create_topic"
        end

        def self.translation_key
          "create_topic"
        end

        def self.signature
          signature_with_schema(
            description:
              "Create a topic as the requesting user. The post may be queued for moderation.",
            parameters: [
              { name: "title", description: "Topic title", type: "string", required: true },
              {
                name: "raw",
                description: "Topic content in Discourse Markdown",
                type: "string",
                required: true,
              },
              { name: "category_id", description: "Category ID", type: "integer" },
              { name: "tags", description: "Tag names", type: "array", item_type: "string" },
              {
                name: "author_username",
                description: "Optional requester username",
                type: "string",
              },
            ],
          )
        end

        def validation_error
          super
        rescue Discourse::InvalidParameters
          error_response(I18n.t("discourse_ai.ai_bot.forum_write.invalid_topic"))
        end

        def invoke
          guardian = requester_guardian!
          title = parameters[:title]
          raw = parameters[:raw]
          tags = topic_tags!
          unless title.is_a?(String) && title.length.between?(1, 300) && raw.is_a?(String) &&
                   raw.length.between?(1, 30_000)
            raise Discourse::InvalidParameters
          end
          author = post_author_fields(guardian.user, parameters[:author_username])
          ensure_tag_audience!(guardian, tags)
          requested_category_id =
            if parameters[:category_id].nil?
              SiteSetting.uncategorized_category_id
            else
              integer_parameter!(:category_id)
            end
          submission =
            NewPostManager.create_topic!(
              guardian:,
              title:,
              raw:,
              category_id: requested_category_id,
              tags:,
            ) do |category_id:, tag_names: nil, resolved_tags: []|
              category = Category.secured(guardian).lock.find_by(id: category_id)
              raise Discourse::InvalidAccess unless category

              guardian.ensure_can_create_topic_on_category!(category)
              ensure_private_write_context!(guardian) if category.read_restricted?
              ensure_tag_audience!(guardian, tag_names, resolved_tags:)
            end
          post = submission.post
          {
            queued: submission.action == :enqueued,
            id: post&.id,
            topic_id: post&.topic_id,
            slug: post&.topic&.slug,
            title: post&.topic&.title || title,
            **author,
          }
        rescue NewPostManager::SubmissionFailed => error
          posting_error(error)
        rescue Discourse::InvalidAccess
          error_response(I18n.t("invalid_access"))
        rescue Discourse::InvalidParameters
          error_response(I18n.t("discourse_ai.ai_bot.forum_write.invalid_topic"))
        end

        private

        def validate_approval_destinations!(guardian)
          guardian.ensure_can_create!(Topic)
          category_id =
            if parameters[:category_id].nil?
              SiteSetting.uncategorized_category_id
            else
              Discourse::Utils.exact_integer(parameters[:category_id])
            end
          category = validate_approval_category!(category_id, guardian)
          guardian.ensure_can_create_topic_on_category!(category)
          ensure_tag_audience!(guardian, topic_tags!)
        end

        def topic_tags!
          tags = parameters.compact.fetch(:tags, [])
          unless tags.is_a?(Array) && tags.length <= 10 && tags.all?(String)
            raise Discourse::InvalidParameters.new(:tags)
          end
          tags
        end

        def ensure_tag_audience!(guardian, tag_names, resolved_tags: [])
          return if tag_names.blank? && resolved_tags.empty?
          return if private_conversation_for?(guardian.user)

          ensure_unrestricted_tags!(guardian, tag_names, existing_tags: resolved_tags)
        end
      end
    end
  end
end
