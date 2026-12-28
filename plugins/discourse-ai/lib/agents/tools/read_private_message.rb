# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class ReadPrivateMessage < McpTool
        prepend PrivateConversationOnly

        MCP_IDENTIFIER = "discourse_read_private_message"

        def self.signature
          {
            name: name,
            description:
              "Reads a private message the requester takes part in, by its topic ID: its title, participants and a page of posts with their full text. A long page comes back shorter; if meta has_more is true, pass the next post number as start_post_number to read on. A post that is too long for one result comes back cut, with truncated set to true; the rest of that post cannot be read.",
            json_schema: mcp_json_schema,
          }
        end

        def invoke
          # only messages the requester takes part in, even for an admin who can open any PM
          mcp_operation.read!(
            mcp_arguments,
            user: context.user,
            guardian: context.user.guardian,
            members_only: true,
          )
        rescue DiscourseMcp::ToolError => e
          error_response(e.message)
        end

        # The bot calls this when the result is too large for the prompt, so the cut
        # falls between posts and the result stays true to what it holds.
        def fit_result(result, fits)
          posts = result[:posts]
          return no_room if posts.blank?

          has_more = result[:meta][:has_more]
          page_of =
            lambda do |count|
              result[:posts] = posts.first(count)
              result[:meta].merge!(returned: count, has_more: count < posts.length || has_more)
              result
            end
          # the most whole posts that fit, at least one
          low = 1
          high = posts.length
          while low < high
            count = (low + high + 1) / 2
            fits.call(page_of.call(count)) ? low = count : high = count - 1
          end
          return result if fits.call(page_of.call(low))

          # a binary search for a long start of the post that fits
          post = result[:posts].first
          raw = post[:raw].to_s
          post[:truncated] = true
          low = 0
          high = raw.length - 1
          while low < high
            length = (low + high + 1) / 2
            post[:raw] = raw[0, length]
            fits.call(result) ? low = length : high = length - 1
          end
          post[:raw] = raw[0, low]
          fits.call(result) ? result : no_room
        end

        protected

        # a short error, so the guard never has to cut a PM in the middle
        def no_room
          error_response(I18n.t("discourse_ai.ai_bot.mcp_tool.no_room"))
        end

        def description_args
          { topic_id: parameters[:topic_id] }
        end
      end
    end
  end
end
