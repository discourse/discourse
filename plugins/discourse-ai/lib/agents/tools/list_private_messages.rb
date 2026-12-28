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
              "Lists the requester's own private messages, newest first: the inbox, sent, archive, unread or new mailbox, or the inbox or archive of a group the requester belongs to. Each message has its topic ID, title, participants and unread state. Use discourse_read_private_message with a topic ID to read one. Page with page and per_page. A long page can come back shorter, with a smaller per_page in meta; to read on, pass meta page + 1 with that per_page.",
            json_schema: mcp_json_schema,
          }
        end

        def invoke
          # only the requester's own messages, even for an admin who can open any mailbox
          mcp_operation.list!(
            mcp_arguments,
            user: context.user,
            guardian: context.user.guardian,
            members_only: true,
          )
        rescue Discourse::InvalidAccess
          error_response(I18n.t("discourse_ai.ai_bot.list_private_messages.errors.not_allowed"))
        rescue DiscourseMcp::ToolError => e
          error_response(e.message)
        end

        # The bot calls this when the page is too large for the prompt. A shorter page
        # uses a per_page that divides the offset, so page + 1 reads on without a gap.
        def fit_result(result, fits)
          messages = result[:messages]
          meta = result[:meta]
          return no_room if messages.blank? || meta.blank?

          offset = meta[:page] * meta[:per_page]
          page_of =
            lambda do |size|
              result.merge(
                messages: messages.first(size),
                meta: meta.merge(page: offset / size, per_page: size, has_more: true),
              )
            end
          # the largest page that fits, then the largest divisor of the offset below it
          low = 0
          high = messages.length - 1
          while low < high
            middle = (low + high + 1) / 2
            fits.call(page_of.call(middle)) ? low = middle : high = middle - 1
          end
          low
            .downto(1)
            .lazy
            .select { |size| (offset % size).zero? }
            .map { |size| page_of.call(size) }
            .find { |page| fits.call(page) } || no_room
        end

        private

        # a short error, so the guard never has to cut a mailbox page in the middle
        def no_room
          error_response(I18n.t("discourse_ai.ai_bot.mcp_tool.no_room"))
        end
      end
    end
  end
end
