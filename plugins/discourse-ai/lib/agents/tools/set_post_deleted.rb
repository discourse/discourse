# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class SetPostDeleted < ForumWriteTool
        def self.name
          "discourse_set_post_deleted"
        end

        def self.translation_key
          "set_post_deleted"
        end

        def self.signature
          signature_with_schema(
            description: "Delete or restore a post authored by the requesting user.",
            parameters: [
              { name: "post_id", description: "Post ID", type: "integer", required: true },
              {
                name: "deleted",
                description: "True to delete, false to restore",
                type: "boolean",
                required: true,
              },
            ],
          )
        end

        def invoke
          guardian = requester_guardian!
          deleted = parameters[:deleted]
          post =
            PostDestroyer.set_deleted_by_author(
              post_id: integer_parameter!(:post_id),
              guardian:,
              deleted:,
            ) { |candidate| ensure_topic_write_access!(candidate.topic, guardian) }
          return error_response(I18n.t("mcp.errors.post_not_found")) unless post

          { post_id: post.id, deleted: }
        rescue Discourse::InvalidAccess
          error_response(I18n.t("invalid_access"))
        rescue Discourse::InvalidParameters
          error_response(I18n.t("discourse_ai.ai_bot.forum_write.invalid_post_deleted"))
        end

        private

        def validate_approval_destinations!(guardian)
          post =
            Post.with_deleted.find_by(
              id: Discourse::Utils.exact_integer(parameters[:post_id]),
              user_id: guardian.user.id,
            )
          raise Discourse::NotFound, I18n.t("mcp.errors.post_not_found") unless post

          topic = Topic.with_deleted.find_by(id: post.topic_id)
          validate_approval_topic!(topic, guardian, allow_deleted: true)
        end
      end
    end
  end
end
