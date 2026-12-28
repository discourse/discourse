# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class ListPrivateMessages < McpTool
        prepend PrivateConversationOnly

        MCP_IDENTIFIER = "discourse_list_private_messages"

        def self.signature
          {
            name: name,
            description:
              "Lists the requester's own private messages, newest first: the inbox, sent, archive, unread or new mailbox, or the inbox or archive of a group the requester belongs to. Each message has its topic ID, title, participants and unread state. Use discourse_read_private_message with a topic ID to read one. Page with page and per_page. A long page comes back with a smaller per_page; read on with meta page + 1 and that per_page.",
            json_schema: mcp_json_schema,
          }
        end

        def invoke
          # only the requester's own messages, even for an admin who can open any mailbox
          result =
            mcp_operation.list!(
              mcp_arguments,
              user: context.user,
              guardian: context.user.guardian,
              members_only: true,
            )
          fit_to_budget(result)
        rescue Discourse::InvalidAccess
          error_response(I18n.t("discourse_ai.ai_bot.list_private_messages.errors.not_allowed"))
        rescue DiscourseMcp::ToolError => e
          error_response(e.message)
        end

        private

        # A shorter page uses a smaller per_page that starts at the same message, so
        # page + 1 with that per_page reads on without skipping any message.
        def fit_to_budget(result)
          budget = result_token_limit
          return result if result_tokens(result) <= budget

          meta = result[:meta]
          offset = meta[:page] * meta[:per_page]
          all = result[:messages]
          # a smaller page must start at the same message
          (all.length - 1).downto(1) do |per_page|
            next if (offset % per_page).nonzero?

            result[:messages] = all.first(per_page)
            result[:meta] = meta.merge(page: offset / per_page, per_page:, has_more: true)
            return result if result_tokens(result) <= budget
          end
          error_response(I18n.t("discourse_ai.ai_bot.list_private_messages.errors.too_large"))
        end
      end
    end
  end
end
