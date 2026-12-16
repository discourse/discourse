#frozen_string_literal: true

module DiscourseAi
  module Agents
    MAX_POSTS = 100

    module Tools
      class Read < Tool
        include ForumRead

        def self.signature
          {
            name: name,
            description: "Will read a topic or a post on this Discourse instance",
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
            ],
          }
        end

        def self.accepted_options
          [option(:read_private, type: :boolean)]
        end

        def self.name
          "read"
        end

        attr_reader :title, :url

        def topic_id
          parameters[:topic_id]
        end

        def post_numbers
          parameters[:post_numbers]
        end

        def invoke
          not_found = { topic_id: topic_id, description: "Topic not found" }
          guardian = forum_guardian

          @title = ""
          @url = nil

          topic = Topic.find_by(id: topic_id.to_i)
          return not_found if !topic || !guardian.can_see?(topic)
          return not_found if topic.private_message? && leave_out_personal_data?(guardian)

          @title = topic.title

          posts =
            Post.secured(guardian).where(topic_id: topic_id).order(:post_number).limit(MAX_POSTS)
          if leave_out_personal_data?(guardian)
            posts = posts.where.not(post_type: Post.types[:whisper])
          end

          post_number = 1
          post_number = post_numbers.first if post_numbers.present?

          @url = topic.relative_url(post_number)

          posts = posts.where("post_number in (?)", post_numbers) if post_numbers.present?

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
        end

        protected

        def description_args
          { title: title, url: url }
        end
      end
    end
  end
end
