# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class ListLatestPosts < McpTool
        include ForumRead

        MCP_IDENTIFIER = "discourse_list_latest_posts"

        def self.signature
          {
            name: name,
            description:
              "Lists the site's 50 newest posts, newest first, with an excerpt of each. Pass meta.next_before_post_id as before_post_id to read the next page. Use discourse_read_post for a post's full text.",
            parameters: mcp_parameters(:before_post_id, :replies_only),
          }
        end

        def self.accepted_options
          [option(:read_private, type: :boolean, default: false)]
        end

        def invoke
          # a page of full posts can be far larger than the model's context
          mcp_operation.list!(
            guardian: forum_guardian,
            before_post_id: parameters[:before_post_id].presence,
            replies_only: parameters[:replies_only] == true,
            include_raw: false,
          )
        end
      end
    end
  end
end
