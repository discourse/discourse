# frozen_string_literal: true

module DiscourseAi
  module Agents
    MAX_POSTS = 100

    module Tools
      class Read < McpTool
        include ForumRead

        MCP_IDENTIFIER = "discourse_read_topic"
        LEGACY_NAME = "read"

        def self.signature
          {
            name: name,
            description:
              "Reads a topic on this Discourse instance. Pass post_numbers to read specific posts, or start_post_number and post_limit (1 to 50) to page through posts.",
            parameters: [
              {
                name: "topic_id",
                description: "the id of the topic to read",
                type: "integer",
                required: true,
              },
              {
                name: "post_numbers",
                description: "the post numbers to read (optional)",
                type: "array",
                item_type: "integer",
                required: false,
              },
              {
                name: "start_post_number",
                description: "the first post number to read when paging (optional, default 1)",
                type: "integer",
                required: false,
              },
              {
                name: "post_limit",
                description: "maximum number of posts to return when paging (optional, 1 to 50)",
                type: "integer",
                required: false,
              },
            ],
          }
        end

        def self.accepted_options
          [option(:read_private, type: :boolean)]
        end

        attr_reader :title, :url

        def topic_id
          parameters[:topic_id]
        end

        def post_numbers
          parameters[:post_numbers]
        end

        def start_post_number
          value = parameters[:start_post_number].to_i
          value.positive? ? value : 1
        end

        def post_limit
          return MAX_POSTS if post_numbers.present?

          parameters[:post_limit].present? ? parameters[:post_limit].to_i.clamp(1, 50) : MAX_POSTS
        end

        def invoke
          not_found = { topic_id: topic_id, description: "Topic not found" }
          guardian = forum_guardian

          @title = ""
          @url = nil

          topic, posts, has_more =
            begin
              mcp_operation.read_posts!(
                topic_id,
                guardian:,
                start_post_number:,
                post_limit:,
                post_numbers:,
                include_whispers: McpAppSetup.private_conversation?(context),
              )
            rescue DiscourseMcp::ToolError
              return not_found
            end

          @title = topic.title

          post_number = post_numbers.present? ? post_numbers.first : start_post_number
          @url = topic.relative_url(post_number)

          content = +<<~TEXT.strip
          title: #{topic.title}
          TEXT

          category_names =
            DiscourseAi::Utils::Search.category_breadcrumb(topic.category, guardian, separator: " ")
          content << "\ncategories: #{category_names}" if category_names.present?

          if guardian.can_see_tags?(topic)
            tags = topic.tags.visible(guardian).pluck(:id, :name).to_h
            if tags.present?
              record_forum_reads(
                guardian,
                tag_ids: tags.keys,
                pm_topic_ids: topic.private_message? ? [topic.id] : [],
              )
              content << "\ntags: #{tags.values.join(", ")}\n\n"
            end
          end

          header = content.dup
          paging =
            post_numbers.blank? &&
              (parameters[:post_limit].present? || parameters[:start_post_number].present?)
          budget = [(llm.max_prompt_tokens * 0.3).to_i, 20_000].min
          first_omitted_post_number = nil
          last_included_post_number = nil
          included_chunks = []
          first_post_prefix = nil

          posts.each_with_index do |post, index|
            author =
              if SiteSetting.enable_names?
                "#{post.user&.name}(#{post.username})"
              else
                post.username
              end
            prefix = "\n\n#{author} said:\n\n"
            chunk = "#{prefix}#{post.raw}"
            if paging && index > 0 && llm.tokenizer.size(content + chunk) > budget
              first_omitted_post_number = post.post_number
              break
            end

            content << chunk
            if paging
              first_post_prefix ||= prefix
              included_chunks << [post.post_number, chunk]
            end
            last_included_post_number = post.post_number
          end

          squished_content = content.squish
          truncated_content =
            truncate(content, max_length: 20_000, percent_length: 0.3, llm: llm).squish

          result = { topic_id: topic_id, content: truncated_content }
          result[:truncated] = true if truncated_content.length < squished_content.length
          result[:post_numbers] = post_numbers if post_numbers.present?
          if paging
            @paged_header = header
            @paged_first_prefix = first_post_prefix
            @paged_chunks = included_chunks
            @paged_tail_next =
              first_omitted_post_number ||
                (has_more && last_included_post_number ? last_included_post_number + 1 : nil)
            result[:has_more] = @paged_tail_next.present?
            result[:next_start_post_number] = @paged_tail_next if @paged_tail_next
          end
          result
        end

        def fit_result(result, fits)
          return nil if @paged_chunks.blank?

          page_of =
            lambda do |count|
              kept = @paged_chunks.first(count)
              candidate = result.dup
              candidate[:content] = (@paged_header + kept.map(&:last).join).squish
              next_start =
                count < @paged_chunks.length ? @paged_chunks[count].first : @paged_tail_next
              candidate[:has_more] = next_start.present?
              if next_start
                candidate[:next_start_post_number] = next_start
              else
                candidate.delete(:next_start_post_number)
              end
              candidate
            end

          low = 1
          high = @paged_chunks.length
          while low < high
            count = (low + high + 1) / 2
            fits.call(page_of.call(count)) ? low = count : high = count - 1
          end
          fitted = page_of.call(low)
          return fitted if fits.call(fitted)

          # First post alone exceeds the guard limit; trim its text if any body content fits.
          base = page_of.call(1)
          base[:truncated] = true
          full_text = base[:content]
          min_length = (@paged_header + @paged_first_prefix.to_s).squish.length + 2
          return no_room(fits) if full_text.length < min_length

          low = min_length
          high = full_text.length - 1
          while low < high
            length = (low + high + 1) / 2
            base[:content] = full_text[0, length]
            fits.call(base) ? low = length : high = length - 1
          end
          base[:content] = full_text[0, low]
          fits.call(base) ? base : no_room(fits)
        end

        protected

        def description_args
          { title: title, url: url }
        end
      end
    end
  end
end
