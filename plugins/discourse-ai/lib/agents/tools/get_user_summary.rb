# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class GetUserSummary < ForumReadTool
        def self.name
          "discourse_get_user_summary"
        end

        def self.translation_key
          "get_user_summary"
        end

        def self.signature
          signature_with_schema(
            description:
              "Get profile-visible activity totals, topics, replies and badges for a user.",
            parameters: [
              { name: "username", description: "Exact username", type: "string", required: true },
            ],
          )
        end

        def invoke
          @result_if_truncated = nil
          username = parameters[:username]
          guardian = read_guardian(require_private_conversation: true)
          user = UserProfileReadQuery.find(username:, guardian:)
          return { status: "not_found", username: } unless user

          summary = UserSummarySerializer.new(UserSummary.new(user, guardian), scope: guardian)
          bounded_read_result(
            summary.as_json.deep_symbolize_keys.merge(username: user.username),
            retry_message: I18n.t("discourse_ai.ai_bot.forum_read.user_summary_too_large"),
          )
        end
      end
    end
  end
end
