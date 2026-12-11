# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class GetPostRevision < ModerationReadTool
        def self.name
          "discourse_get_post_revision"
        end

        def self.translation_key
          "get_post_revision"
        end

        def self.signature
          signature_with_schema(
            description:
              "Get a visible revision of a post. Omit revision to get the latest visible revision.",
            parameters: [
              { name: "post_id", description: "Post ID", type: "integer", required: true },
              { name: "revision", description: "Revision number starting at 2", type: "integer" },
            ],
          )
        end

        def invoke
          guardian = moderation_guardian!
          post_id = Discourse::Utils.exact_integer(parameters[:post_id])
          post = PostRevision.moderatable_post(guardian:, post_id:) if post_id&.positive?
          return error_response(I18n.t("mcp.errors.post_not_found")) unless post

          if post.topic.private_message? &&
               !(
                 options[:include_private_messages] &&
                   Topic
                     .with_deleted
                     .private_messages_for_user(guardian.user)
                     .exists?(id: post.topic_id)
               )
            return error_response(I18n.t("mcp.errors.post_not_found"))
          end

          unless parameters[:revision].nil?
            number = Discourse::Utils.exact_integer(parameters[:revision])
            unless number && number >= 2
              return error_response(I18n.t("mcp.errors.post_revision_not_found"))
            end
          end
          revision = PostRevision.find_visible_for(post, guardian, number:)
          return error_response(I18n.t("mcp.errors.post_revision_not_found")) unless revision

          bounded_read_result(
            PostRevisionSerializer.new(revision, root: false, scope: guardian).as_json,
            retry_message: I18n.t("discourse_ai.ai_bot.moderation_read.result_too_large"),
          )
        rescue Discourse::InvalidAccess
          not_allowed
        end
      end
    end
  end
end
