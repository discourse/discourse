# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      # For tools whose results only the requester may read, such as staff data or their
      # own bookmarks. Other readers of a shared conversation would see the reply, so these
      # tools show only in a private conversation. invoke checks again, because a saved
      # call can run where the tool is hidden.
      module PrivateConversationOnly
        def self.prepended(base)
          base.singleton_class.prepend(ClassMethods)
        end

        module ClassMethods
          def available_for_context?(context)
            # the role check is cheaper, and the audience lookup runs several queries
            super && !!context&.private_conversation_for_tools?
          end
        end

        def invoke
          if !McpAppSetup.private_conversation?(context)
            return(
              error_response(I18n.t("discourse_ai.ai_bot.mcp_tool.private_conversation_required"))
            )
          end

          super
        end
      end
    end
  end
end
