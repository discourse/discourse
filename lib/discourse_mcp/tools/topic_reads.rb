# frozen_string_literal: true

module DiscourseMcp
  module Tools
    class ReadTopicPosts
      REQUIRED_SCOPES = [Scopes::CONTENT_READ].freeze
      INPUT_SCHEMA =
        SchemaDefinition.object(
          required: %w[topic_id selection_mode],
          topic_id: SchemaDefinition.integer(minimum: 1),
          selection_mode: SchemaDefinition.string(enum: TopicPostSelectionQuery::MODES),
          limit: SchemaDefinition.integer(minimum: 1, maximum: TopicPostSelectionQuery::MAX_LIMIT),
          post_ids:
            SchemaDefinition.array(
              items: SchemaDefinition.integer(minimum: 1),
              min_items: 1,
              max_items: TopicPostSelectionQuery::MAX_LIMIT,
            ),
          post_number: SchemaDefinition.integer(minimum: 1),
          usernames:
            SchemaDefinition.array(
              items: SchemaDefinition.string(min_length: 1, max_length: 60),
              min_items: 1,
              max_items: TopicPostSelectionQuery::MAX_LIMIT,
            ),
          replies_only: SchemaDefinition::BOOLEAN,
        )
      OUTPUT_SCHEMA =
        SchemaDefinition.object(
          topic_id: SchemaDefinition.integer,
          selection_mode: SchemaDefinition.string,
          posts: SchemaDefinition.array(items: SchemaDefinition::OBJECT),
          meta: SchemaDefinition::OBJECT,
        )

      def self.call(arguments:, request_context:)
        result =
          TopicPostSelectionQuery.call(
            **arguments.symbolize_keys.except(:topic_id, :selection_mode),
            topic_id: arguments["topic_id"],
            selection_mode: arguments["selection_mode"],
            guardian: request_context.guardian,
          ) do |topic|
            ToolHelpers.ensure_private_message_scope!(topic, request_context, access: :read)
          end
        raise DiscourseMcp::ToolError, I18n.t("mcp.errors.topic_not_found") unless result

        ToolHelpers.text_and_structured(
          topic_id: result.topic.id,
          selection_mode: result.selection_mode,
          posts:
            result.posts.map { |post| ToolHelpers.evidence_post_json(post, include_raw: true) },
          meta: {
            visible_stream_size: result.visible_stream_size,
            selected: result.selected,
            returned: result.posts.length,
            max_requests: %w[post_ids around_post].include?(result.selection_mode) ? 1 : 2,
            exhaustive: false,
          },
        )
      rescue TopicPostSelectionQuery::InvalidSelection
        raise DiscourseMcp::ToolError, I18n.t("mcp.errors.invalid_post_selection")
      end
    end

    class GetPostReplies
      REQUIRED_SCOPES = [Scopes::CONTENT_READ].freeze
      INPUT_SCHEMA =
        SchemaDefinition.object(
          required: %w[post_id],
          post_id: SchemaDefinition.integer(minimum: 1),
          mode: SchemaDefinition.string(enum: PostRepliesQuery::MODES, default: "reply_ids"),
          after_post_number: SchemaDefinition.integer(minimum: 0),
        )
      OUTPUT_SCHEMA =
        SchemaDefinition.object(
          optional: %w[posts replies],
          post_id: SchemaDefinition.integer,
          mode: SchemaDefinition.string,
          posts: SchemaDefinition.array(items: SchemaDefinition::OBJECT),
          replies: SchemaDefinition.array(items: SchemaDefinition::OBJECT),
          meta: SchemaDefinition::OBJECT,
        )

      def self.call(arguments:, request_context:)
        mode = arguments.fetch("mode", "reply_ids")
        result =
          PostRepliesQuery.call(
            post_id: arguments["post_id"],
            mode:,
            after_post_number: arguments["after_post_number"],
            guardian: request_context.guardian,
          ) do |post|
            ToolHelpers.ensure_private_message_scope!(post.topic, request_context, access: :read)
          end
        raise DiscourseMcp::ToolError, I18n.t("mcp.errors.post_not_found") unless result

        if mode == "reply_ids"
          return(
            ToolHelpers.text_and_structured(
              post_id: result.post.id,
              mode:,
              replies: result.replies,
              meta: {
                returned: result.replies.length,
                exhaustive: false,
                upstream_bounded: "recursive descendants up to depth 1000",
              },
            )
          )
        end

        posts = result.posts
        page_limit = PostRepliesQuery::DIRECT_REPLIES_LIMIT if mode == "direct_replies"
        ToolHelpers.text_and_structured(
          post_id: result.post.id,
          mode:,
          posts: posts.map { |post| ToolHelpers.evidence_post_json(post, include_raw: true) },
          meta: {
            returned: posts.length,
            has_more: nil,
            page_was_full: (posts.length == page_limit if page_limit),
            upstream_limit: page_limit || "site max_reply_history",
          },
        )
      rescue PostRepliesQuery::InvalidSelector
        raise DiscourseMcp::ToolError, I18n.t("mcp.errors.invalid_reply_mode")
      end
    end

    class ListLatestPosts
      REQUIRED_SCOPES = [Scopes::CONTENT_READ].freeze
      INPUT_SCHEMA =
        SchemaDefinition.object(
          required: [],
          before_post_id: SchemaDefinition.integer(minimum: 1),
          replies_only: SchemaDefinition::BOOLEAN,
          limit:
            SchemaDefinition.integer(
              minimum: 1,
              maximum: LatestPostsQuery::PAGE_SIZE,
              default: LatestPostsQuery::PAGE_SIZE,
            ),
        )
      OUTPUT_SCHEMA =
        SchemaDefinition.object(
          posts: SchemaDefinition.array(items: SchemaDefinition::OBJECT),
          meta: SchemaDefinition::OBJECT,
        )

      def self.call(arguments:, request_context:)
        before_post_id = arguments["before_post_id"]
        replies_only = arguments.fetch("replies_only", false)
        page_size =
          Discourse::Utils.exact_integer(arguments.fetch("limit", LatestPostsQuery::PAGE_SIZE))
        page =
          LatestPostsQuery.new(
            user: request_context.user,
            guardian: request_context.guardian,
          ).public_page(before_post_id:, replies_only:, page_size:)

        ToolHelpers.text_and_structured(
          posts:
            page.posts.map do |post|
              ToolHelpers.evidence_post_json(
                post,
                excerpt: ToolHelpers.post_excerpt(post, request_context.guardian),
                include_raw: true,
              )
            end,
          meta: {
            before_post_id:,
            upstream_page_size: page_size,
            upstream_returned: page.scanned_count,
            returned: page.posts.length,
            has_more: nil,
            page_was_full: page.scanned_count == page_size,
            next_before_post_id: page.next_before_post_id,
            replies_only_projection: replies_only,
            anonymous_cache_seconds: 60,
          },
        )
      end
    end

    class GetTopicViewStats
      REQUIRED_SCOPES = [Scopes::CONTENT_READ].freeze
      INPUT_SCHEMA =
        SchemaDefinition.object(
          required: %w[topic_id],
          topic_id: SchemaDefinition.integer(minimum: 1),
          from: SchemaDefinition.string(pattern: "^[0-9]{4}-[0-9]{2}-[0-9]{2}$"),
          to: SchemaDefinition.string(pattern: "^[0-9]{4}-[0-9]{2}-[0-9]{2}$"),
        )
      OUTPUT_SCHEMA =
        SchemaDefinition.object(
          topic_id: SchemaDefinition.integer,
          view_stats: SchemaDefinition.array(items: SchemaDefinition::OBJECT),
          meta: SchemaDefinition::OBJECT,
        )

      def self.call(arguments:, request_context:)
        guardian = request_context.guardian
        topic = TopicViewStatsQuery.find_topic(topic_id: arguments.fetch("topic_id"), guardian:)
        raise DiscourseMcp::ToolError, I18n.t("mcp.errors.topic_not_found") unless topic
        ToolHelpers.ensure_private_message_scope!(topic, request_context, access: :read)

        from = parse_date(arguments["from"]) if arguments["from"]
        to = parse_date(arguments["to"]) if arguments["to"]
        stats = TopicViewStatsQuery.call(topic:, guardian:, from:, to:)
        rows = stats.map { |stat| { viewed_at: stat.viewed_at.iso8601, views: stat.views } }

        ToolHelpers.text_and_structured(
          topic_id: topic.id,
          view_stats: rows,
          meta: {
            from: arguments["from"],
            to: arguments["to"],
            default_range_days: (TopicViewStatsQuery::DEFAULT_RANGE_DAYS unless from || to),
            upstream_max_rows: TopicViewStatsQuery::MAX_STATS,
            returned: rows.length,
          },
        )
      end

      def self.parse_date(value)
        Date.iso8601(value)
      rescue Date::Error
        raise DiscourseMcp::ToolError, I18n.t("mcp.errors.invalid_date")
      end
      private_class_method :parse_date
    end

    class GetTopic
      REQUIRED_SCOPES = [Scopes::CONTENT_READ].freeze
      INPUT_SCHEMA =
        SchemaDefinition.object(
          required: %w[topic_id],
          topic_id: SchemaDefinition.integer(minimum: 1),
          post_limit:
            SchemaDefinition.integer(
              minimum: 1,
              maximum: TopicReadQuery::MAX_PAGE_SIZE,
              default: TopicReadQuery::DEFAULT_PAGE_SIZE,
            ),
          start_post_number: SchemaDefinition.integer(minimum: 1),
        )
      OUTPUT_SCHEMA =
        SchemaDefinition.object(
          optional: ["plugin_data"],
          plugin_data: SchemaDefinition::OBJECT,
          id: SchemaDefinition.integer,
          title: SchemaDefinition.string,
          slug: SchemaDefinition.string,
          category_id: SchemaDefinition.integer(nullable: true),
          tags: SchemaDefinition.array(items: SchemaDefinition.string),
          posts_count: SchemaDefinition.integer,
          created_at: SchemaDefinition.string,
          last_posted_at: SchemaDefinition.string(nullable: true),
          closed: SchemaDefinition::BOOLEAN,
          archived: SchemaDefinition::BOOLEAN,
          url: SchemaDefinition.string,
          posts: SchemaDefinition.array(items: SchemaDefinition::OBJECT),
          meta: SchemaDefinition::OBJECT,
        )

      def self.call(arguments:, request_context:)
        guardian = request_context.guardian
        limit = arguments.fetch("post_limit", TopicReadQuery::DEFAULT_PAGE_SIZE).to_i
        start_post_number = arguments.fetch("start_post_number", 1).to_i
        page =
          TopicReadQuery.call(
            topic_id: arguments.fetch("topic_id").to_i,
            guardian:,
            start_post_number:,
            limit:,
          ) do |topic|
            ToolHelpers.ensure_private_message_scope!(topic, request_context, access: :read)
          end
        raise DiscourseMcp::ToolError, I18n.t("mcp.errors.topic_not_found") unless page

        topic = page.topic
        visible_tag_ids = ToolHelpers.visible_tag_ids([topic], guardian)
        result =
          ToolHelpers.topic_json(topic, guardian, visible_tag_ids:).merge(
            posts:
              page.posts.map { |post| ToolHelpers.evidence_post_json(post, include_raw: true) },
            meta: {
              start_post: start_post_number,
              returned: page.posts.length,
              has_more: page.has_more,
            },
          )
        plugin_data = ToolHelpers.topic_plugin_data([topic], request_context)
        result[:plugin_data] = plugin_data[topic.id] if plugin_data[topic.id].present?
        ToolHelpers.text_and_structured(result)
      end
    end

    class GetPost
      REQUIRED_SCOPES = [Scopes::CONTENT_READ].freeze
      INPUT_SCHEMA = SchemaDefinition.object(post_id: SchemaDefinition.integer(minimum: 1))
      OUTPUT_SCHEMA =
        SchemaDefinition.object(
          optional: %w[accepted_answer topic_accepted_answer],
          id: SchemaDefinition.integer,
          topic_id: SchemaDefinition.integer,
          topic_slug: SchemaDefinition.string(nullable: true),
          post_number: SchemaDefinition.integer,
          username: SchemaDefinition.string(nullable: true),
          created_at: SchemaDefinition.string,
          raw: SchemaDefinition.string,
          truncated: SchemaDefinition::BOOLEAN,
          accepted_answer: SchemaDefinition::BOOLEAN_OR_NULL,
          topic_accepted_answer: SchemaDefinition::BOOLEAN_OR_NULL,
        )

      def self.call(arguments:, request_context:)
        post = ToolHelpers.visible_post!(arguments.fetch("post_id"), request_context)
        result =
          ToolHelpers.evidence_post_json(post, include_raw: true).slice(
            :id,
            :topic_id,
            :topic_slug,
            :post_number,
            :username,
            :created_at,
            :raw,
            :truncated,
            :accepted_answer,
            :topic_accepted_answer,
          )
        ToolHelpers.text_and_structured(result)
      end
    end

    class ListTopics
      REQUIRED_SCOPES = [Scopes::CONTENT_READ].freeze
      INPUT_SCHEMA =
        SchemaDefinition.object(
          required: [],
          limit: SchemaDefinition.integer(minimum: 1, maximum: TopicListingQuery::MAX_RESULTS),
        )
      OUTPUT_SCHEMA =
        SchemaDefinition.object(topics: SchemaDefinition.array(items: SchemaDefinition::OBJECT))

      def self.call(arguments:, request_context:)
        limit =
          arguments
            .fetch("limit", TopicListingQuery::DEFAULT_LIMIT)
            .to_i
            .clamp(1, TopicListingQuery::MAX_RESULTS)
        topics = TopicListingQuery.latest(guardian: request_context.guardian, limit:)
        ActiveRecord::Associations::Preloader.new(records: topics, associations: :tags).call
        visible_tag_ids = ToolHelpers.visible_tag_ids(topics, request_context.guardian)
        ToolHelpers.text_and_structured(
          topics:
            topics.map do |topic|
              ToolHelpers.topic_json(topic, request_context.guardian, visible_tag_ids:)
            end,
        )
      end
    end

    class ListCategories
      REQUIRED_SCOPES = [Scopes::CONTENT_READ].freeze
      INPUT_SCHEMA = SchemaDefinition::EMPTY_INPUT
      OUTPUT_SCHEMA =
        SchemaDefinition.object(categories: SchemaDefinition.array(items: SchemaDefinition::OBJECT))

      def self.call(arguments:, request_context:)
        categories = Category.secured(request_context.guardian).order(:position, :id).limit(500)
        ToolHelpers.text_and_structured(
          categories:
            categories.map do |category|
              {
                id: category.id,
                name: category.name,
                slug: category.slug,
                parent_category_id: category.parent_category_id,
                topic_count: category.topic_count,
              }
            end,
        )
      end
    end

    class ListTags
      REQUIRED_SCOPES = [Scopes::CONTENT_READ].freeze
      INPUT_SCHEMA =
        SchemaDefinition.object(
          required: [],
          limit: SchemaDefinition.integer(minimum: 1, maximum: 200),
        )
      OUTPUT_SCHEMA =
        SchemaDefinition.object(tags: SchemaDefinition.array(items: SchemaDefinition::OBJECT))

      def self.call(arguments:, request_context:)
        guardian = request_context.guardian
        count_column = Tag.topic_count_column(guardian)
        limit = arguments.fetch("limit", 100).to_i.clamp(1, 200)
        tags = DiscourseTagging.visible_tags(guardian).order(count_column => :desc).limit(limit)
        ToolHelpers.text_and_structured(
          tags:
            tags.map do |tag|
              { id: tag.id, name: tag.name, topic_count: tag.public_send(count_column) }
            end,
        )
      end
    end
  end
end
