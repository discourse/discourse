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

        def invoke
          guardian = requester_guardian!
          title = parameters[:title]
          raw = parameters[:raw]
          tags = parameters.compact.fetch(:tags, [])
          unless title.is_a?(String) && title.length.between?(1, 300) && raw.is_a?(String) &&
                   raw.length.between?(1, 30_000) && tags.is_a?(Array) && tags.length <= 10 &&
                   tags.all? { |tag| tag.is_a?(String) }
            raise Discourse::InvalidParameters
          end
          author = post_author_fields(guardian.user, parameters[:author_username])
          submission =
            NewPostManager.create_topic!(
              guardian:,
              title:,
              raw:,
              category_id: (integer_parameter!(:category_id) unless parameters[:category_id].nil?),
              tags:,
            ) do |category|
              category ||= Category.find_by(id: SiteSetting.uncategorized_category_id)
              ensure_private_write_context!(guardian) if category&.read_restricted?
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
          validate_approval_category!(category_id, guardian)
        end
      end
    end
  end
end
