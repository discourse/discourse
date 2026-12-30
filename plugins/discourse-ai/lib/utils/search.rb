# frozen_string_literal: true

module DiscourseAi
  module Utils
    class Search
      # arbitrary but we need something safe here
      MAX_RESULTS_LIMIT = 200

      def self.perform_search(
        search_query: nil,
        category: nil,
        user: nil,
        order: nil,
        max_posts: nil,
        tags: nil,
        before: nil,
        after: nil,
        status: nil,
        hyde: true,
        max_results: 20,
        current_user: nil,
        guardian: nil,
        result_style: :compact,
        exclude_private_messages: false
      )
        max_results = max_results.to_i
        raise ArgumentError, "max_results must be a positive integer" if max_results <= 0
        max_results = MAX_RESULTS_LIMIT if max_results > MAX_RESULTS_LIMIT

        search_terms = []

        search_terms << search_query.strip if search_query.present?
        search_terms << "category:#{category}" if category.present?
        search_terms << "user:#{user}" if user.present?
        search_terms << "order:#{order}" if order.present?
        search_terms << "max_posts:#{max_posts}" if max_posts.present?
        search_terms << "tags:#{tags}" if tags.present?
        search_terms << "before:#{before}" if before.present?
        search_terms << "after:#{after}" if after.present?
        search_terms << "status:#{status}" if status.present?

        metadata_guardian = guardian
        guardian ||= Guardian.new(current_user)

        search_string = search_terms.join(" ").to_s

        begin
          results =
            DiscourseMcp::Tools::Search.execute(
              search_string,
              search_type: :full_page,
              guardian:,
              exclude_private_messages:,
            )
        rescue Discourse::InvalidParameters
          results = nil
        rescue Discourse::InvalidAccess => e
          return(
            {
              args: {
                search_query:,
                category:,
                user:,
                order:,
                max_posts:,
                tags:,
                before:,
                after:,
                status:,
                max_results:,
              }.compact,
              rows: [],
              instruction: I18n.t("invalid_access"),
              error: e.message,
            }
          )
        end

        results_limit = max_results

        should_try_semantic_search =
          SiteSetting.ai_embeddings_enabled && SiteSetting.ai_embeddings_semantic_search_enabled &&
            search_query.present?

        max_semantic_results = max_results / 4
        results_limit = results_limit - max_semantic_results if should_try_semantic_search

        posts = results&.posts || []
        posts = posts[0..results_limit.to_i - 1]
        regular_search_result_post_ids = posts.map(&:id).to_set

        if should_try_semantic_search
          semantic_search = DiscourseAi::Embeddings::SemanticSearch.new(guardian)
          topic_ids = Set.new(posts.map(&:topic_id))

          search = ::Search.new(search_string, guardian:, exclude_private_messages:)

          semantic_results = nil
          begin
            semantic_results = semantic_search.search_for_topics(search.term, hyde: hyde)
          rescue DiscourseAi::Inference::EmbeddingInferenceError,
                 DiscourseAi::Embeddings::ProviderPausedError
            semantic_results = nil
          rescue StandardError => error
            Discourse.warn_exception(error, message: "Semantic search failed")
          end

          if semantic_results
            semantic_results = search.apply_filters(semantic_results)

            semantic_results.each do |post|
              next if exclude_private_messages && post.topic&.private_message?
              next if topic_ids.include?(post.topic_id)

              topic_ids << post.topic_id
              posts << post

              break if posts.length >= max_results
            end
          end
        end

        # Construct search_args hash for consistent return format
        search_args = {
          search_query:,
          category:,
          user:,
          order:,
          max_posts:,
          tags:,
          before:,
          after:,
          status:,
          max_results:,
        }.compact

        if posts.blank?
          { args: search_args, rows: [], instruction: "nothing was found, expand your search" }
        else
          if SiteSetting.tagging_enabled
            if metadata_guardian
              pm_tag_ids = {}
              tags =
                posts.flat_map do |post|
                  topic = post.topic
                  next [] unless metadata_guardian.can_see_tags?(topic)

                  candidates = topic.tags.to_a
                  pm_tag_ids[topic.id] = candidates.map(&:id) if topic.private_message?
                  candidates
                end
              visible_ids = DiscourseTagging.visible_tag_ids(tags, metadata_guardian)
              if block_given?
                pm_topic_ids =
                  pm_tag_ids.filter_map do |topic_id, ids|
                    topic_id if ids.any? { |id| visible_ids.include?(id) }
                  end
                yield visible_ids, pm_topic_ids
              end
              hidden_tags = tags.reject { |tag| visible_ids.include?(tag.id) }.map(&:name)
            else
              tags = posts.flat_map { |post| post.topic.tags.to_a }
              visible_ids = DiscourseTagging.visible_tag_ids(tags, Guardian.new)
              hidden_tags = tags.reject { |tag| visible_ids.include?(tag.id) }.map(&:name)
            end
          end
          format_results(posts, args: search_args, result_style: result_style) do |post|
            format_row(
              topic: post.topic,
              post:,
              hidden_tags:,
              guardian: metadata_guardian,
              excerpt:
                if search_query.present? && regular_search_result_post_ids.include?(post.id)
                  results.blurb(post, scope: guardian)
                end,
            )
          end
        end
      end

      def self.format_row(topic:, post: nil, hidden_tags: nil, excerpt: nil, guardian: nil)
        row = {
          title: topic.title,
          # this is deliberate, we don't want to repeat https://example.com/ in every result, but we need subfolder
          url: post ? post.relative_url : topic.relative_url,
          username: post ? post.user&.username : topic.user&.username,
          excerpt: excerpt.presence || (post ? post.excerpt : topic.excerpt),
          created: post ? post.created_at : topic.created_at,
          category: category_breadcrumb(topic.category, guardian),
          likes: post ? post.like_count : topic.like_count,
          topic_views: topic.views,
          topic_likes: topic.like_count,
          # deliberate - we don't want the number of "replies" in the Discourse sense, this is total number or replies to topic
          topic_replies: topic.posts_count - 1,
        }

        if SiteSetting.tagging_enabled && (!guardian || guardian.can_see_tags?(topic))
          tag_names =
            if hidden_tags
              visible_tag_names(topic.tags, hidden_tags)
            else
              topic.visible_tags(guardian || Guardian.new).map(&:name).presence&.join(", ")
            end
          row[:tags] = tag_names if tag_names
        end

        row
      end

      def self.category_breadcrumb(category, guardian, separator: " > ")
        [category&.parent_category, category].filter_map do |item|
            item&.name if !guardian || guardian.can_see_category?(item)
          end
          .join(separator)
      end

      def self.visible_tag_names(tags, hidden_tags)
        return nil unless SiteSetting.tagging_enabled && tags.present?
        visible = tags.map(&:name) - hidden_tags
        visible.presence&.join(", ")
      end

      def self.format_results(rows, args: nil, result_style:)
        rows = rows&.map { |row| yield row } if block_given?
        column_names = nil

        if result_style == :compact
          index = -1
          column_indexes = {}

          rows =
            rows&.map do |data|
              new_row = []
              data.each do |key, value|
                found_index = column_indexes[key.to_s] ||= (index += 1)
                new_row[found_index] = value
              end
              new_row
            end
          column_names = column_indexes.keys
        end

        result = { rows: rows }
        result[:column_names] = column_names if column_names
        result[:args] = args if args
        result
      end
    end
  end
end
