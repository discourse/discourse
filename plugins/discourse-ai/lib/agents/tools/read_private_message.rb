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
              "Reads a private message the requester takes part in, by its topic ID: its title, participants and a page of posts with their full text. A long page comes back shorter; if meta has_more is true, pass the next post number as start_post_number to read on. A post that is too long for one result comes back cut, with truncated set to true.",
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

        # the same budget Read uses for topic content
        def fit_to_budget(result)
          posts = result[:posts]
          budget = [(llm.max_prompt_tokens * 0.3).to_i, 20_000].min
          while posts.length > 1 && tokens(result) > budget
            posts.pop
            result[:meta][:has_more] = true
          end
          result[:meta][:returned] = posts.length
          return result if tokens(result) <= budget
          return too_large if posts.empty?

          post = posts.first
          raw = post[:raw].to_s
          post[:raw] = ""
          post[:truncated] = true
          room = budget - tokens(result)
          return too_large if room < 0

          # JSON escaping can make the cut text longer than its token count
          while room > 0
            post[:raw] = llm.tokenizer.truncate(
              raw,
              room,
              strict: SiteSetting.ai_strict_token_counting,
            )
            return result if tokens(result) <= budget
            room /= 2
          end
          post[:raw] = ""
          result
        end

        def too_large
          error_response(I18n.t("discourse_ai.ai_bot.read_private_message.errors.too_large"))
        end

        def tokens(result)
          llm.tokenizer.size(result.to_json)
        end
      end
    end
  end
end
