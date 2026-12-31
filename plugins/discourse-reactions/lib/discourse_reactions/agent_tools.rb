# frozen_string_literal: true

module DiscourseReactions
  module AgentTools
    class SetPostReaction < DiscourseAi::Agents::Tools::McpTool
      MCP_IDENTIFIER = "discourse_reactions_post_reaction_set"

      def self.signature
        {
          name: name,
          description:
            "Adds, changes, or removes the requester's reaction on a visible non-PM post. Repeating the requester's current reaction removes it. Personal messages are not supported.",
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
      rescue RateLimiter::LimitExceeded => e
        error_response(e.description)
      rescue DiscourseMcp::ToolError => e
        error_response(e.message)
      end

      protected

      def description_args
        { post_id: parameters[:post_id], reaction: parameters[:reaction] }
      end
    end
  end
end
