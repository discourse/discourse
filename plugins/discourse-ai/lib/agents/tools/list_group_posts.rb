# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class ListGroupPosts < GroupDirectoryReadTool
        def self.name
          "discourse_list_group_posts"
        end

        def self.translation_key
          "list_group_posts"
        end

        def self.signature
          signature_from_schema(
            description: "List visible posts by group members, newest first.",
            input_schema: DiscourseMcp::Tools::ListGroupPosts::INPUT_SCHEMA,
          )
        end

        def invoke
          read_groups do |guardian, args|
            if args.key?("before_post_id") && args.key?("before")
              return error_response(I18n.t("mcp.errors.group_post_single_cursor"))
            end

            group = visible_group!(guardian, name: args.fetch("name"))
            limit = args.fetch("limit", 20)
            filters = args.slice("before_post_id", "before", "category_id").symbolize_keys
            page = group.posts_page(guardian, filters, limit:)
            posts = page.posts
            has_more = page.has_more
            {
              posts:
                posts.map do |post|
                  {
                    id: post.id,
                    topic_id: post.topic_id,
                    post_number: post.post_number,
                    username: post.user&.username,
                    created_at: post.created_at.iso8601,
                    excerpt: ContentLocalization.post_excerpt(post, guardian),
                  }
                end,
              meta: {
                limit:,
                has_more:,
                next_before_post_id: (posts.last.id if has_more),
              },
            }
          end
        end
      end
    end
  end
end
