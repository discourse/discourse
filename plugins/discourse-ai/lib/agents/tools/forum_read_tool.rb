# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class ForumReadTool < Tool
        AuthenticationRequired = Class.new(Discourse::InvalidAccess)

        def self.accepted_options
          [option(:read_private, type: :boolean)]
        end

        attr_reader :result_if_truncated

        private

        def post_evidence(post)
          {
            id: post.id,
            post_number: post.post_number,
            username: post.username,
            raw: post.raw,
            hidden: post.hidden?,
            deleted: post.trashed?,
          }
        end

        def topic_evidence(topic)
          {
            id: topic.id,
            title: topic.title,
            url: topic.relative_url,
            category_id: topic.category_id,
            posts_count: topic.posts_count,
            reply_count: topic.reply_count,
            views: topic.views,
            like_count: topic.like_count,
            bumped_at: topic.bumped_at&.iso8601,
            closed: topic.closed,
            archived: topic.archived,
          }
        end

        def bounded_read_result(result, retry_message:, post_id: nil)
          @result_if_truncated = error_response(retry_message)
          @result_if_truncated[:post_id] = post_id if post_id
          token_limit = [20_000, (llm.max_prompt_tokens * 0.3).to_i].min
          llm.tokenizer.size(result.to_json) > token_limit ? @result_if_truncated : result
        end

        def read_guardian(require_private_conversation: false, enabled: options[:read_private])
          guardian =
            configured_read_guardian(require_private_conversation:, enabled:) || Guardian.new
          ensure_forum_read_access!(guardian)
          guardian
        end

        def ensure_forum_read_access!(guardian)
          raise AuthenticationRequired if guardian.anonymous? && SiteSetting.login_required?
        end

        def configured_read_guardian(require_private_conversation:, enabled:)
          return unless context.allow_private_forum_reads && enabled && context.user

          guardian = context.guardian || context.user.guardian
          return if guardian.user != context.user
          if require_private_conversation || context.topic_id || context.channel_id
            return unless private_conversation_for?(guardian.user)
          end

          guardian
        end

        def can_read_target_topic?(topic, guardian)
          !topic.private_message? ||
            (
              guardian.authenticated? &&
                Topic.private_messages_for_user(guardian.user).exists?(id: topic.id)
            )
        end
      end
    end
  end
end
