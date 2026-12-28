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
              "Reads a private message the requester takes part in, by its topic ID: its title, participants and a page of posts with their full text. A long page comes back shorter; if meta has next_start_post, pass it as start_post_number to read on. A post that is too long for one result comes back cut, with truncated set to true.",
            json_schema: mcp_json_schema,
          }
        end

        def invoke
          # only messages the requester takes part in, even for an admin who can open any PM
          result =
            mcp_operation.read!(
              mcp_arguments,
              user: context.user,
              guardian: context.user.guardian,
              members_only: true,
            )
          fit_to_budget(result)
        rescue DiscourseMcp::ToolError => e
          error_response(e.message)
        end

        protected

        def description_args
          { topic_id: parameters[:topic_id] }
        end

        private

        def fit_to_budget(result)
          budget = result_token_limit
          all = result[:posts].dup
          more_after_page = result[:meta][:has_more]
          count = all.length
          loop do
            # each candidate is measured with the paging fields it will carry
            page_of(result, all, count, more_after_page)
            return result if result_tokens(result) <= budget
            break if count <= 1
            count -= 1
          end
          return too_large if count.zero?

          posts = result[:posts]

          post = posts.first
          raw = post[:raw].to_s
          post[:raw] = ""
          post[:truncated] = true
          room = budget - result_tokens(result)
          return too_large if room < 0

          # JSON escaping can make the cut text longer than its token count
          tries = 0
          while room > 0
            post[:raw] = llm.tokenizer.truncate(
              raw,
              room,
              strict: SiteSetting.ai_strict_token_counting,
            )
            over = result_tokens(result) - budget
            return result if over <= 0
            tries += 1
            # take off the overflow for the first few tries, which keeps the most text,
            # then halve, so the loop stays short
            room = tries <= 3 && over < room / 2 ? room - over : room / 2
          end
          post[:raw] = ""
          result
        end

        def page_of(result, all, count, more_after_page)
          posts = all.first(count)
          has_more = more_after_page || count < all.length
          result[:posts] = posts
          result[:meta] = result[:meta].except(:next_start_post).merge(
            returned: posts.length,
            has_more:,
          )
          if has_more && posts.present?
            result[:meta][:next_start_post] = posts.last[:post_number] + 1
          end
        end

        def too_large
          error_response(I18n.t("discourse_ai.ai_bot.read_private_message.errors.too_large"))
        end
      end
    end
  end
end
