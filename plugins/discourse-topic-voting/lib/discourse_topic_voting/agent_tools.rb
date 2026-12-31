# frozen_string_literal: true

module DiscourseTopicVoting
  module AgentTools
    class SetTopicVote < DiscourseAi::Agents::Tools::McpTool
      prepend DiscourseAi::Agents::Tools::PrivateConversationOnly

      MCP_IDENTIFIER = "discourse_topic_voting_vote_set"

      def self.signature
        {
          name: name,
          description:
            "Casts or removes the requester's vote on a visible votable non-PM topic. Personal messages are not supported.",
          json_schema: mcp_json_schema,
        }
      end

      def self.available_for_context?(context)
        super && available_on_site? && context&.user.is_a?(User) && context.user.human?
      end

      def invoke
        if !context&.user.is_a?(User) || !context.user.human? || !self.class.available_on_site?
          return error_response(I18n.t("invalid_access"))
        end

        mcp_operation.set!(mcp_arguments, guardian: context.user.guardian, private_messages: false)
      rescue Discourse::InvalidAccess
        error_response(I18n.t("invalid_access"))
      rescue Discourse::InvalidParameters, DiscourseMcp::ToolError => e
        error_response(e.message)
      end

      protected

      def description_args
        { topic_id: parameters[:topic_id], voted: parameters[:voted] }
      end
    end
  end
end
