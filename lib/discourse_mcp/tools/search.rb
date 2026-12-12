# frozen_string_literal: true

module DiscourseMcp
  module Tools
    class Search
      REQUIRED_SCOPES = [Scopes::CONTENT_READ].freeze
      INPUT_SCHEMA =
        SchemaDefinition.object(
          required: %w[query],
          query:
            SchemaDefinition.string(min_length: 1, max_length: ForumSearchQuery::MAX_QUERY_LENGTH),
          max_results:
            SchemaDefinition.integer(
              minimum: 1,
              maximum: ForumSearchQuery::MAX_TOPICS,
              default: ForumSearchQuery::DEFAULT_TOPICS,
            ),
        )
      OUTPUT_SCHEMA =
        SchemaDefinition.object(
          results: SchemaDefinition.array(items: SchemaDefinition::OBJECT),
          meta: SchemaDefinition::OBJECT,
        )

      def self.call(arguments:, request_context:)
        page =
          ForumSearchQuery.topics(
            query: arguments.fetch("query").to_s,
            guardian: request_context.guardian,
            limit: arguments.fetch("max_results", ForumSearchQuery::DEFAULT_TOPICS),
            include_private_messages: request_context.has_scopes?(Scopes::PRIVATE_MESSAGES_READ),
          )
        ToolHelpers.text_and_structured(
          results: page.topics.map { |topic| topic.slice(:id, :slug, :title).symbolize_keys },
          meta: {
            total: page.topics.length,
            has_more: page.has_more,
          },
        )
      rescue Discourse::InvalidParameters
        raise DiscourseMcp::ToolError, I18n.t("mcp.errors.invalid_search_query")
      end
    end

    class FilterTopics
      REQUIRED_SCOPES = [Scopes::CONTENT_READ].freeze
      INPUT_SCHEMA =
        SchemaDefinition.object(
          required: [],
          filter: SchemaDefinition.string(max_length: TopicListingQuery::MAX_FILTER_LENGTH),
          view: SchemaDefinition.string(enum: TopicListingQuery::VIEWS, default: "filtered"),
          top_period: SchemaDefinition.string(enum: TopicListingQuery::TOP_PERIODS),
          page: SchemaDefinition.integer(minimum: 0, default: 0),
          per_page:
            SchemaDefinition.integer(
              minimum: 1,
              maximum: TopicListingQuery::MAX_RESULTS,
              default: TopicListingQuery::DEFAULT_PER_PAGE,
            ),
        )
      OUTPUT_SCHEMA =
        SchemaDefinition.object(
          results: SchemaDefinition.array(items: SchemaDefinition::OBJECT),
          meta: SchemaDefinition::OBJECT,
        )

      def self.call(arguments:, request_context:)
        view = arguments.fetch("view", "filtered")
        page = arguments.fetch("page", 0)
        per_page = arguments.fetch("per_page", TopicListingQuery::DEFAULT_PER_PAGE)
        listing =
          TopicListingQuery.filter(
            guardian: request_context.guardian,
            view:,
            filter: arguments["filter"],
            top_period: arguments["top_period"],
            hot_as_daily_top: true,
            page:,
            per_page:,
          )

        topics = listing.topics
        visible_tag_ids = ToolHelpers.visible_tag_ids(topics, request_context.guardian)
        plugin_data = ToolHelpers.topic_plugin_data(topics, request_context)
        results =
          topics.map do |topic|
            result = ToolHelpers.discovery_topic_json(topic, visible_tag_ids)
            result[:plugin_data] = plugin_data[topic.id] if plugin_data[topic.id].present?
            result
          end
        ToolHelpers.text_and_structured(
          results:,
          meta: {
            view:,
            top_period: listing.top_period,
            page:,
            per_page:,
            returned: results.length,
            has_more: listing.has_more,
          },
        )
      rescue TopicListingQuery::InvalidFilter => error
        raise DiscourseMcp::ToolError, I18n.t("mcp.errors.#{error.reason}")
      end
    end

    class SearchPosts
      REQUIRED_SCOPES = [Scopes::CONTENT_READ].freeze
      INPUT_SCHEMA =
        SchemaDefinition.object(
          required: %w[query],
          query:
            SchemaDefinition.string(min_length: 1, max_length: ForumSearchQuery::MAX_QUERY_LENGTH),
          page:
            SchemaDefinition.integer(
              minimum: 1,
              maximum: ForumSearchQuery::MAX_POST_PAGE,
              default: 1,
            ),
        )
      OUTPUT_SCHEMA =
        SchemaDefinition.object(
          posts: SchemaDefinition.array(items: SchemaDefinition::OBJECT),
          topics: SchemaDefinition.array(items: SchemaDefinition::OBJECT),
          users: SchemaDefinition.array(items: SchemaDefinition::OBJECT),
          categories: SchemaDefinition.array(items: SchemaDefinition::OBJECT),
          groups: SchemaDefinition::ARRAY,
          tags: SchemaDefinition.array(items: SchemaDefinition.string),
          meta: SchemaDefinition::OBJECT,
        )

      def self.call(arguments:, request_context:)
        query = arguments.fetch("query")
        page = arguments.fetch("page", 1)
        guardian = request_context.guardian
        results =
          ForumSearchQuery.posts(
            query:,
            guardian:,
            page:,
            include_private_messages: request_context.has_scopes?(Scopes::PRIVATE_MESSAGES_READ),
          )

        posts = results.posts
        ActiveRecord::Associations::Preloader.new(
          records: posts,
          associations: [:post_search_data, { user: :primary_group }, { topic: %i[category tags] }],
        ).call
        topics = posts.map(&:topic).compact.uniq(&:id)
        visible_tag_ids = ToolHelpers.visible_tag_ids(topics, guardian)

        ToolHelpers.text_and_structured(
          posts:
            posts.map do |post|
              ToolHelpers.evidence_post_json(post, excerpt: results.blurb(post, scope: guardian))
            end,
          topics: topics.map { |topic| search_topic_json(topic, visible_tag_ids) },
          users: users_json(posts),
          categories: categories_json(topics),
          groups: [],
          tags:
            topics
              .flat_map do |topic|
                topic.tags.select { |tag| visible_tag_ids.include?(tag.id) }.map(&:name)
              end
              .uniq,
          meta: {
            page:,
            returned: posts.length,
            has_more: results.more_full_page_results == true,
            exhaustive: false,
            term: results.term || query,
          },
        )
      rescue Discourse::InvalidParameters
        raise DiscourseMcp::ToolError, I18n.t("mcp.errors.invalid_search_query")
      end

      def self.search_topic_json(topic, visible_tag_ids)
        {
          id: topic.id,
          slug: topic.slug,
          title: topic.title,
          category_id: topic.category_id,
          posts_count: topic.posts_count,
          reply_count: topic.reply_count,
          views: topic.views,
          like_count: topic.like_count,
          created_at: topic.created_at.iso8601,
          last_posted_at: topic.last_posted_at&.iso8601,
          closed: topic.closed,
          archived: topic.archived,
          tags: topic.tags.select { |tag| visible_tag_ids.include?(tag.id) }.map(&:name),
        }
      end
      private_class_method :search_topic_json

      def self.users_json(posts)
        posts
          .filter_map(&:user)
          .uniq(&:id)
          .map do |user|
            {
              id: user.id,
              username: user.username,
              name: SiteSetting.enable_names? ? user.name : nil,
              avatar_template: user.avatar_template,
              primary_group_name: user.primary_group&.name,
            }
          end
      end
      private_class_method :users_json

      def self.categories_json(topics)
        topics
          .filter_map(&:category)
          .uniq(&:id)
          .map { |category| { id: category.id, name: category.name, slug: category.slug } }
      end
      private_class_method :categories_json
    end
  end
end
