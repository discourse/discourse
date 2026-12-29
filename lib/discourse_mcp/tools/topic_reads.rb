# frozen_string_literal: true

module DiscourseMcp
  module Tools
    class ReadTopicPosts
      REQUIRED_SCOPES = [Scopes::CONTENT_READ].freeze
      SELECTION_KEYS = {
        "latest" => %w[limit replies_only],
        "earliest" => %w[limit replies_only],
        "post_ids" => %w[post_ids],
        "around_post" => %w[post_number limit],
        "usernames" => %w[usernames limit replies_only],
      }.freeze
      INPUT_SCHEMA =
        SchemaDefinition.object(
          required: %w[topic_id selection_mode],
          topic_id: SchemaDefinition.integer(minimum: 1),
          selection_mode:
            SchemaDefinition.string(enum: %w[latest earliest post_ids around_post usernames]),
          limit: SchemaDefinition.integer(minimum: 1, maximum: 50),
          post_ids:
            SchemaDefinition.array(
              items: SchemaDefinition.integer(minimum: 1),
              min_items: 1,
              max_items: 50,
            ),
          post_number: SchemaDefinition.integer(minimum: 1),
          usernames:
            SchemaDefinition.array(
              items: SchemaDefinition.string(min_length: 1, max_length: 60),
              min_items: 1,
              max_items: 50,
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
        ToolHelpers.text_and_structured(
          read!(arguments, guardian: request_context.guardian) do |topic|
            ToolHelpers.ensure_private_message_scope!(topic, request_context, access: :read)
          end,
        )
      end

      def self.read!(
        arguments,
        guardian:,
        include_deleted: true,
        include_private_messages: true,
        include_whispers: true
      )
        validate_selection!(arguments)
        topic_scope = include_deleted ? Topic.with_deleted : Topic.all
        topic = topic_scope.find_by(id: arguments.fetch("topic_id"))
        if topic.blank? || (!include_private_messages && topic.private_message?) ||
             !guardian.can_see?(topic)
          raise DiscourseMcp::ToolError, I18n.t("mcp.errors.topic_not_found")
        end
        yield topic if block_given?

        selection_mode = arguments.fetch("selection_mode")
        limit = arguments.fetch("limit", 20)
        stream_size = nil
        selected_ids = nil
        posts = nil

        if selection_mode == "post_ids"
          selected_ids = arguments.fetch("post_ids")
        elsif selection_mode == "around_post"
          posts =
            around_posts(
              topic,
              arguments.fetch("post_number"),
              limit,
              guardian.user,
              include_deleted:,
              include_whispers:,
            )
        else
          stream_size, selected_ids =
            stream_selection(topic, arguments, guardian, include_deleted:, include_whispers:)
        end

        posts ||=
          posts_for_ids(
            topic,
            selected_ids,
            guardian.user,
            guardian,
            include_deleted:,
            include_whispers:,
          )
        {
          topic_id: topic.id,
          selection_mode:,
          posts: posts.map { |post| ToolHelpers.evidence_post_json(post, include_raw: true) },
          meta: {
            visible_stream_size: stream_size,
            selected: selected_ids&.length || posts.length,
            returned: posts.length,
            max_requests: %w[post_ids around_post].include?(selection_mode) ? 1 : 2,
            exhaustive: false,
          },
        }
      end

      def self.validate_selection!(arguments)
        selection_mode = arguments["selection_mode"]
        allowed_keys = SELECTION_KEYS[selection_mode]
        supplied_keys = arguments.filter_map { |key, value| key unless value.nil? }
        supplied_selection_keys = supplied_keys - %w[topic_id selection_mode]
        required_key = "post_ids" if selection_mode == "post_ids"
        required_key = "post_number" if selection_mode == "around_post"
        required_key = "usernames" if selection_mode == "usernames"

        if allowed_keys.blank? ||
             supplied_selection_keys.any? { |key| allowed_keys.exclude?(key) } ||
             (required_key && arguments[required_key].blank?)
          raise DiscourseMcp::ToolError, I18n.t("mcp.errors.invalid_post_selection")
        end
      end
      private_class_method :validate_selection!

      def self.stream_selection(
        topic,
        arguments,
        guardian,
        include_deleted: true,
        include_whispers: true
      )
        options = { limit: 1, include_suggested: false, include_related: false }
        if arguments.fetch("selection_mode") == "usernames"
          options[:username_filters] = arguments.fetch("usernames")
        end
        topic_view = TopicView.new(topic, guardian.user, options)
        posts = guardian.filter_hidden_posts(topic_view.filtered_posts, category: topic.category)
        posts = posts.where(deleted_at: nil) if !include_deleted
        posts = posts.where.not(post_type: Post.types[:whisper]) if !include_whispers
        stream_size = posts.count
        posts = posts.where("posts.post_number > 1") if arguments["replies_only"]
        limit = arguments.fetch("limit", 20)
        selected_ids =
          if arguments.fetch("selection_mode") == "latest"
            posts.reorder(sort_order: :desc).limit(limit).pluck(:id).reverse
          else
            posts.reorder(sort_order: :asc).limit(limit).pluck(:id)
          end
        [stream_size, selected_ids]
      end
      private_class_method :stream_selection

      def self.around_posts(
        topic,
        post_number,
        limit,
        user,
        include_deleted: true,
        include_whispers: true
      )
        if include_deleted && include_whispers
          topic_view =
            TopicView.new(
              topic,
              user,
              post_number:,
              limit:,
              include_suggested: false,
              include_related: false,
            )
          return(
            posts_visible_to_guardian(
              topic_view.posts,
              topic,
              topic_view.guardian,
              include_deleted:,
              include_whispers:,
            ).first(limit)
          )
        end

        topic_view =
          TopicView.new(topic, user, limit: 1, include_suggested: false, include_related: false)
        guardian = topic_view.guardian
        scope = guardian.filter_hidden_posts(topic_view.filtered_posts, category: topic.category)
        scope = scope.where(deleted_at: nil) if !include_deleted
        scope = scope.where.not(post_type: Post.types[:whisper]) if !include_whispers

        before_limit = limit == 1 ? 0 : [limit / 4, 1].max
        before_scope = scope.where("posts.post_number < ?", post_number).reorder(sort_order: :desc)
        before_ids = before_limit > 0 ? before_scope.limit(before_limit).pluck(:id).reverse : []
        after_ids =
          scope
            .where("posts.post_number >= ?", post_number)
            .reorder(sort_order: :asc)
            .limit(limit - before_ids.length)
            .pluck(:id)
        if before_ids.length + after_ids.length < limit
          before_ids = before_scope.limit(limit - after_ids.length).pluck(:id).reverse
        end
        selected_ids = before_ids + after_ids

        posts_for_ids(topic, selected_ids, user, guardian, include_deleted:, include_whispers:)
      end
      private_class_method :around_posts

      def self.posts_for_ids(
        topic,
        post_ids,
        user,
        guardian,
        include_deleted: true,
        include_whispers: true
      )
        topic_view =
          TopicView.new(
            topic,
            user,
            post_ids:,
            limit: 50,
            include_suggested: false,
            include_related: false,
          )
        visible_posts =
          posts_visible_to_guardian(
            topic_view.posts,
            topic,
            guardian,
            include_deleted:,
            include_whispers:,
          )
        posts = visible_posts.index_by(&:id)
        post_ids.filter_map { |post_id| posts[post_id] }
      end
      private_class_method :posts_for_ids

      def self.posts_visible_to_guardian(
        posts,
        topic,
        guardian,
        include_deleted: true,
        include_whispers: true
      )
        posts.select do |post|
          next false if !include_deleted && post.trashed?
          next false if !include_whispers && post.whisper?

          post.association(:topic).target = topic
          guardian.can_see?(post)
        end
      end
      private_class_method :posts_visible_to_guardian
    end

    class GetPostReplies
      REQUIRED_SCOPES = [Scopes::CONTENT_READ].freeze
      DIRECT_REPLIES_LIMIT = 20
      MODES = %w[reply_ids direct_replies reply_history].freeze
      INPUT_SCHEMA =
        SchemaDefinition.object(
          required: %w[post_id],
          post_id: SchemaDefinition.integer(minimum: 1, description: "ID of the post"),
          mode:
            SchemaDefinition.string(
              enum: %w[reply_ids direct_replies reply_history],
              default: "reply_ids",
              description:
                "reply_ids lists the IDs of all replies below the post. direct_replies returns up to 20 posts that reply to it. reply_history returns the posts it replies to (default reply_ids)",
            ),
          after_post_number:
            SchemaDefinition.integer(
              minimum: 0,
              description:
                "For direct_replies, only return replies after this post number, to read the next page",
            ),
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
        ToolHelpers.text_and_structured(
          read!(
            arguments.fetch("post_id"),
            guardian: request_context.guardian,
            mode: arguments.fetch("mode", "reply_ids"),
            after_post_number: arguments["after_post_number"],
          ) do |topic|
            ToolHelpers.ensure_private_message_scope!(topic, request_context, access: :read)
          end,
        )
      end

      # The block runs each caller's own check on the topic before replies load.
      def self.read!(
        post_id,
        guardian:,
        mode: "reply_ids",
        after_post_number: nil,
        include_raw: true
      )
        post = ToolHelpers.visible_post_for!(post_id, guardian)
        yield post.topic if block_given?
        if MODES.exclude?(mode)
          raise DiscourseMcp::ToolError, I18n.t("mcp.errors.invalid_reply_mode")
        end

        return reply_ids_result(post, guardian) if mode == "reply_ids"

        posts =
          if mode == "direct_replies"
            direct_replies(post, after_post_number, guardian)
          else
            reply_history(post, guardian)
          end

        {
          post_id: post.id,
          mode:,
          posts:
            posts.map do |reply|
              ToolHelpers.evidence_post_json(
                reply,
                excerpt: include_raw ? nil : ToolHelpers.post_excerpt(reply, guardian),
                include_raw:,
              )
            end,
          meta: {
            returned: posts.length,
            has_more: nil,
            page_was_full: mode == "direct_replies" ? posts.length == DIRECT_REPLIES_LIMIT : nil,
            upstream_limit:
              mode == "direct_replies" ? DIRECT_REPLIES_LIMIT : "site max_reply_history",
          },
        }
      end

      def self.reply_ids_result(post, guardian)
        replies = post.reply_ids(guardian)
        reply_posts = Post.with_deleted.where(id: replies.pluck(:id)).index_by(&:id)
        visible_replies =
          replies.select do |reply|
            reply_post = reply_posts[reply[:id]]
            next false if reply_post.blank?

            reply_post.association(:topic).target = post.topic
            guardian.can_see?(reply_post)
          end

        {
          post_id: post.id,
          mode: "reply_ids",
          replies: visible_replies,
          meta: {
            returned: visible_replies.length,
            exhaustive: false,
            upstream_bounded: "recursive descendants up to depth 1000",
          },
        }
      end
      private_class_method :reply_ids_result

      def self.direct_replies(post, after_post_number, guardian)
        after_post_number = [after_post_number.to_i, 1].max
        post_ids =
          post
            .replies
            .secured(guardian)
            .where(post_number: after_post_number + 1..)
            .order(:post_number)
            .limit(DIRECT_REPLIES_LIMIT)
            .pluck(:id)
        posts_for_ids(post.topic, post_ids, guardian)
      end
      private_class_method :direct_replies

      def self.reply_history(post, guardian)
        topic_view =
          TopicView.new(
            post.topic,
            guardian.user,
            include_suggested: false,
            include_related: false,
            reply_history_for: post.id,
          )
        topic_view.posts.select { |reply| guardian.can_see?(reply) }
      end
      private_class_method :reply_history

      def self.posts_for_ids(topic, post_ids, guardian)
        return [] if post_ids.empty?

        topic_view =
          TopicView.new(
            topic,
            guardian.user,
            post_ids:,
            include_related: false,
            include_suggested: false,
          )
        posts = topic_view.posts.index_by(&:id)
        post_ids.filter_map do |post_id|
          post = posts[post_id]
          post if guardian.can_see?(post)
        end
      end
      private_class_method :posts_for_ids
    end

    class ListLatestPosts
      REQUIRED_SCOPES = [Scopes::CONTENT_READ].freeze
      INPUT_SCHEMA =
        SchemaDefinition.object(
          required: [],
          before_post_id:
            SchemaDefinition.integer(
              minimum: 1,
              description: "Only list posts older than this post ID, to read the next page",
            ),
          replies_only:
            SchemaDefinition::BOOLEAN.merge(description: "Leave out the first post of each topic"),
        )
      OUTPUT_SCHEMA =
        SchemaDefinition.object(
          posts: SchemaDefinition.array(items: SchemaDefinition::OBJECT),
          meta: SchemaDefinition::OBJECT,
        )

      def self.call(arguments:, request_context:)
        ToolHelpers.text_and_structured(
          list!(
            guardian: request_context.guardian,
            before_post_id: arguments["before_post_id"],
            replies_only: arguments.fetch("replies_only", false),
          ),
        )
      end

      def self.list!(guardian:, before_post_id: nil, replies_only: false, include_raw: true)
        posts =
          LatestPostsQuery.new(user: guardian.user, guardian:).public_posts(before_post_id:).to_a
        rows = replies_only ? posts.select { |post| post.post_number > 1 } : posts

        {
          posts:
            rows.map do |post|
              ToolHelpers.evidence_post_json(
                post,
                excerpt: ToolHelpers.post_excerpt(post, guardian),
                include_raw:,
              )
            end,
          meta: {
            before_post_id:,
            upstream_page_size: LatestPostsQuery::PAGE_SIZE,
            upstream_returned: posts.length,
            returned: rows.length,
            has_more: nil,
            page_was_full: posts.length == LatestPostsQuery::PAGE_SIZE,
            next_before_post_id: posts.last&.id,
            replies_only_projection: replies_only,
            anonymous_cache_seconds: 60,
          },
        }
      end
    end

    class GetTopicViewStats
      REQUIRED_SCOPES = [Scopes::CONTENT_READ].freeze
      INPUT_SCHEMA =
        SchemaDefinition.object(
          required: %w[topic_id],
          topic_id: SchemaDefinition.integer(minimum: 1, description: "ID of the topic"),
          from:
            SchemaDefinition.string(
              pattern: "^[0-9]{4}-[0-9]{2}-[0-9]{2}$",
              description: "First day to include, as YYYY-MM-DD (default 30 days ago)",
            ),
          to:
            SchemaDefinition.string(
              pattern: "^[0-9]{4}-[0-9]{2}-[0-9]{2}$",
              description: "Last day to include, as YYYY-MM-DD (default today)",
            ),
        )
      OUTPUT_SCHEMA =
        SchemaDefinition.object(
          topic_id: SchemaDefinition.integer,
          view_stats: SchemaDefinition.array(items: SchemaDefinition::OBJECT),
          meta: SchemaDefinition::OBJECT,
        )

      def self.call(arguments:, request_context:)
        ToolHelpers.text_and_structured(
          read!(
            arguments.fetch("topic_id"),
            guardian: request_context.guardian,
            from: arguments["from"],
            to: arguments["to"],
          ) do |topic|
            ToolHelpers.ensure_private_message_scope!(topic, request_context, access: :read)
          end,
        )
      end

      # The block runs each caller's own check on the topic before stats load.
      def self.read!(topic_id, guardian:, from: nil, to: nil)
        topic = Topic.find_by(id: topic_id)
        if topic.blank? || !guardian.can_see?(topic)
          raise DiscourseMcp::ToolError, I18n.t("mcp.errors.topic_not_found")
        end
        yield topic if block_given?

        range_from = from ? parse_date(from) : 30.days.ago.to_date
        range_to = to ? parse_date(to) : Date.current
        stats = TopicViewStatsQuery.call(topic:, guardian:, from: range_from, to: range_to)
        rows =
          stats.map do |stat|
            {
              viewed_at: stat.viewed_at.iso8601,
              views: stat.anonymous_views + stat.logged_in_views,
            }
          end

        {
          topic_id: topic.id,
          view_stats: rows,
          meta: {
            from:,
            to:,
            default_range_days: from || to ? nil : 30,
            upstream_max_rows: TopicViewStatsQuery::MAX_STATS,
            returned: rows.length,
          },
        }
      end

      def self.parse_date(value)
        Date.iso8601(value)
      rescue Date::Error, TypeError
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
          post_limit: SchemaDefinition.integer(minimum: 1, maximum: 50, default: 5),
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
        limit = arguments.fetch("post_limit", 5)
        start_post_number = arguments.fetch("start_post_number", 1)
        topic, posts, has_more =
          read_posts!(
            arguments.fetch("topic_id"),
            guardian: request_context.guardian,
            start_post_number:,
            post_limit: limit,
          ) { |t| ToolHelpers.ensure_private_message_scope!(t, request_context, access: :read) }
        visible_tag_ids =
          if request_context.guardian.can_see_tags?(topic)
            ToolHelpers.visible_tag_ids([topic], request_context.guardian)
          else
            Set.new
          end
        result =
          ToolHelpers.topic_json(topic, request_context.guardian, visible_tag_ids:).merge(
            posts: posts.map { |post| ToolHelpers.evidence_post_json(post, include_raw: true) },
            meta: {
              start_post: start_post_number,
              returned: posts.length,
              has_more:,
            },
          )
        plugin_data = ToolHelpers.topic_plugin_data([topic], request_context)
        result[:plugin_data] = plugin_data[topic.id] if plugin_data[topic.id].present?
        ToolHelpers.text_and_structured(result)
      end

      def self.read_posts!(
        topic_id,
        guardian:,
        start_post_number: 1,
        post_limit: 5,
        post_numbers: nil,
        include_whispers: true
      )
        topic = Topic.find_by(id: topic_id.to_i)
        if topic.blank? || !guardian.can_see?(topic)
          raise DiscourseMcp::ToolError, I18n.t("mcp.errors.topic_not_found")
        end
        yield topic if block_given?

        scope = Post.secured(guardian).where(topic_id: topic.id).order(:post_number)
        scope = scope.where.not(post_type: Post.types[:whisper]) if !include_whispers

        if post_numbers.present?
          posts =
            scope.where(post_number: post_numbers).limit(post_limit).includes(:topic, :user).to_a
          has_more = false
        else
          posts =
            scope
              .where(post_number: start_post_number..)
              .limit(post_limit + 1)
              .includes(:topic, :user)
              .to_a
          has_more = posts.length > post_limit
          posts = posts.first(post_limit)
        end

        [topic, posts, has_more]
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
          uploads: SchemaDefinition.array(items: PostUploads::UPLOAD_SCHEMA),
        )

      def self.call(arguments:, request_context:)
        post =
          find_visible_post!(
            post_id: arguments.fetch("post_id"),
            guardian: request_context.guardian,
          )
        ToolHelpers.ensure_private_message_scope!(post.topic, request_context, access: :read)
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
        uploads = PostUploads.visible(PostUploads.for_post(post), request_context)
        result[:uploads] = uploads.map { |upload| PostUploads.as_json(upload) }
        ToolHelpers.text_and_structured(result)
      end

      def self.find_visible_post!(
        guardian:,
        post_id: nil,
        topic_id: nil,
        post_number: nil,
        include_deleted: true,
        include_private_messages: true,
        include_whispers: true,
        require_topic_visibility: true
      )
        post_scope = include_deleted ? Post.with_deleted : Post.all
        post =
          if post_id.present?
            post_scope.includes(:user).find_by(id: post_id)
          elsif topic_id.present? && post_number.present?
            post_scope.includes(:user).find_by(topic_id:, post_number:)
          end

        topic_scope = include_deleted ? Topic.with_deleted : Topic.all
        topic = topic_scope.find_by(id: post&.topic_id) if post
        post.association(:topic).target = topic if post && topic

        if post.blank? || topic.blank? || (!include_private_messages && topic.private_message?) ||
             (!include_whispers && post.whisper?) ||
             (require_topic_visibility && !guardian.can_see?(topic)) ||
             !guardian.can_see_post?(post)
          raise DiscourseMcp::ToolError, I18n.t("mcp.errors.post_not_found")
        end

        post
      end
    end

    class ListTopics
      REQUIRED_SCOPES = [Scopes::CONTENT_READ].freeze
      INPUT_SCHEMA =
        SchemaDefinition.object(
          required: [],
          limit: SchemaDefinition.integer(minimum: 1, maximum: 50),
        )
      OUTPUT_SCHEMA =
        SchemaDefinition.object(topics: SchemaDefinition.array(items: SchemaDefinition::OBJECT))

      def self.call(arguments:, request_context:)
        ToolHelpers.text_and_structured(
          list!(guardian: request_context.guardian, limit: arguments["limit"]),
        )
      end

      def self.list!(guardian:, limit: nil)
        limit = (limit || 30).to_i.clamp(1, 50)
        topics = TopicQuery.new(guardian.user).list_latest.topics.first(limit)
        ActiveRecord::Associations::Preloader.new(records: topics, associations: :tags).call
        visible_tag_ids = ToolHelpers.visible_tag_ids(topics, guardian)
        { topics: topics.map { |topic| ToolHelpers.topic_json(topic, guardian, visible_tag_ids:) } }
      end
    end

    class ListCategories
      REQUIRED_SCOPES = [Scopes::CONTENT_READ].freeze
      INPUT_SCHEMA = SchemaDefinition::EMPTY_INPUT
      OUTPUT_SCHEMA =
        SchemaDefinition.object(categories: SchemaDefinition.array(items: SchemaDefinition::OBJECT))

      def self.call(arguments:, request_context:)
        ToolHelpers.text_and_structured(list!(guardian: request_context.guardian))
      end

      def self.list!(guardian:, limit: 500)
        categories, visible_parent_ids =
          visible_categories(
            guardian:,
            limit:,
            columns: %i[id name slug parent_category_id topic_count],
          )
        {
          categories:
            categories.map do |category|
              {
                id: category.id,
                name: category.name,
                slug: category.slug,
                parent_category_id:
                  (
                    if visible_parent_ids.include?(category.parent_category_id)
                      category.parent_category_id
                    end
                  ),
                topic_count: category.topic_count,
              }
            end,
        }
      end

      def self.visible_categories(guardian:, limit: 500, columns: nil)
        secured = Category.secured(guardian)
        relation = secured.order(:position, :id).limit(limit)
        relation = relation.select(*columns) if columns
        categories = relation.to_a
        parent_ids = categories.filter_map(&:parent_category_id).uniq
        visible_parent_ids =
          parent_ids.present? ? secured.where(id: parent_ids).pluck(:id).to_set : Set.new
        [categories, visible_parent_ids]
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
        column = Tag.topic_count_column(request_context.guardian)
        tags = Tag.order(column => :desc).limit(arguments.fetch("limit", 100).to_i.clamp(1, 200))
        visible = DiscourseTagging.filter_visible(tags, request_context.guardian)
        ToolHelpers.text_and_structured(
          tags:
            visible.map do |tag|
              { id: tag.id, name: tag.name, topic_count: tag.public_send(column) }
            end,
        )
      end
    end
  end
end
