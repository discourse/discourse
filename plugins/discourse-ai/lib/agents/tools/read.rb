# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class Read < McpTopicReadTool
        MCP_IDENTIFIER = "discourse_read_topic"
        LEGACY_POST_LIMIT = 100

        def self.signature
          {
            name: name,
            description:
              "Read a topic. Use post_numbers for an exact selection, or post_limit and start_post_number for a page. Pass the returned next_post_number as start_post_number for the next page.",
            parameters:
              workflow_parameters +
                mcp_parameters(
                  :post_limit,
                  :start_post_number,
                  descriptions: {
                    post_limit: "Maximum number of posts per page.",
                    start_post_number: "First post number to include.",
                  },
                ),
          }
        end

        def self.workflow_parameters
          [
            *mcp_parameters(:topic_id, descriptions: { topic_id: "ID of the topic to read." }),
            {
              name: "post_numbers",
              description: "The post numbers to read",
              type: "array",
              item_type: "integer",
            },
          ]
        end

        def self.accepted_options
          [option(:read_private, type: :boolean)]
        end

        def self.legacy_name
          "read"
        end

        def self.translation_key
          legacy_name
        end

        attr_reader :title, :url

        def topic_id
          parameters[:topic_id]
        end

        def post_numbers
          parameters[:post_numbers]
        end

        def invoke
          @title = ""
          guardian = read_guardian
          topic = DiscourseMcp::ToolHelpers.find_visible_topic!(topic_id.to_i, guardian:)
          @title = topic.title
          if parameters[:post_limit].present? || parameters[:start_post_number].present?
            return read_page(topic, guardian)
          end

          posts =
            operation.visible_posts(topic:, guardian:, limit: LEGACY_POST_LIMIT, post_numbers:)

          post_number = 1
          post_number = post_numbers.first if post_numbers.present?

          @url = topic.relative_url(post_number)

          content = +<<~TEXT.strip
          title: #{topic.title}
          TEXT

          category_names = [
            topic.category&.parent_category&.name,
            topic.category&.name,
          ].compact.join(" ")
          content << "\ncategories: #{category_names}" if category_names.present?

          if topic.tags.length > 0
            tags = DiscourseTagging.filter_visible(topic.tags, Guardian.new)
            content << "\ntags: #{tags.map(&:name).join(", ")}\n\n" if tags.length > 0
          end

          posts.each do |post|
            author =
              if SiteSetting.enable_names?
                "#{post.user&.name}(#{post.username})"
              else
                post.username
              end
            content << "\n\n#{author} said:\n\n#{post.raw}"
          end

          truncated_content =
            truncate(content, max_length: 20_000, percent_length: 0.3, llm: llm).squish

          result = { topic_id: topic_id, content: truncated_content }
          result[:post_numbers] = post_numbers if post_numbers.present?
          result
        rescue DiscourseMcp::ToolError => error
          { topic_id:, description: error.message }
        end

        protected

        def description_args
          { title: title, url: url }
        end

        private

        def read_page(topic, guardian)
          arguments = mcp_arguments
          start_post_number = arguments.fetch("start_post_number", 1)
          @url = topic.relative_url(start_post_number)
          Completions::PostPage.new(
            operation.read(
              topic:,
              guardian:,
              limit: arguments.fetch("post_limit", 5),
              start_post_number:,
            ),
            cursor: :next_post_number,
          )
        end
      end
    end
  end
end
