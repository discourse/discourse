# frozen_string_literal: true

module DiscourseAi
  module InferredConcepts
    # Aggregates topic activity per concept for the admin activity map.
    #
    # - views: logged-in views from topic_view_stats in the date range, or, when
    #   a group is given, post_timings by group members on posts created in the
    #   range. Anonymous traffic is never counted.
    # - posts: posts created in the range (by group members when a group is given)
    # - sentiment: posts above the sentiment threshold for the active model
    #
    # Topics count towards their concepts and all of the concepts' ancestors.
    class ActivityMap
      MAX_TOP_TOPICS = 5
      PARTICIPANTS_PAGE_SIZE = 60
      MAX_PARTICIPANTS_PAGE_SIZE = 200
      NEIGHBOR_MIN_SIMILARITY = 0.25
      MAX_NEIGHBORS_PER_CONCEPT = 3
      # The map is for a high-level picture, so it shows a fixed number of the
      # most active concepts (plus their ancestors), chosen in SQL.
      LIMIT = 50

      def initialize(
        start_date:,
        end_date:,
        guardian:,
        category_ids: [],
        group_id: nil,
        metric: "views"
      )
        @metric = metric.to_s == "posts" ? "posts" : "views"
        @start_date = start_date
        @end_date = end_date
        @guardian = guardian
        @category_ids = Array(category_ids).map(&:to_i).reject(&:zero?)
        @group_id = group_id.presence&.to_i
        # Activity is always that of logged-in users: these groups have no
        # group_users rows and mean "no group filter".
        @group_id = nil if ActivityReport::ALL_LOGGED_IN_GROUP_IDS.include?(@group_id)
      end

      def call
        rows = most_active_concepts
        concepts = rows.index_by { |row| row[:id] }
        ids = concepts.keys.to_set

        {
          concepts: rows,
          neighbors: neighbors(concepts).select { |n| ids.include?(n[:a]) && ids.include?(n[:b]) },
          group_views: @group_id.present?,
        }
      end

      # Top topics and participants for one concept (and its descendants)
      # under the same filters.
      #
      # With `participants_offset`, only the next page of participants is returned.
      def concept_details(concept_id, participants_offset: nil, participants_limit: nil)
        topics = topic_metrics(subtree_of: concept_id.to_i)
        topic_ids = topics.map(&:id)
        limit =
          (participants_limit.presence || PARTICIPANTS_PAGE_SIZE).to_i.clamp(
            1,
            MAX_PARTICIPANTS_PAGE_SIZE,
          )
        offset = participants_offset.to_i.clamp(0, nil)

        if topic_ids.empty?
          return { top_topics: { views: [], posts: [] }, participants: [], participants_count: 0 }
        end

        rows = participants(topic_ids, limit:, offset:)
        page = {
          participants: rows.map { |row| row.except(:total) },
          participants_count: rows.first&.dig(:total) || 0,
        }
        return page if participants_offset.present?

        concept_topics = topics
        top_topics =
          %i[views posts].index_with do |metric|
            concept_topics
              .select { |topic| topic.public_send(metric) > 0 }
              .max_by(MAX_TOP_TOPICS) { |topic| topic.public_send(metric) }
              .map do |topic|
                {
                  id: topic.id,
                  title: topic.title,
                  url: "#{Discourse.base_path}/t/#{topic.slug}/#{topic.id}",
                  views: topic.views,
                  posts: topic.posts,
                }
              end
          end

        page.merge(top_topics: top_topics)
      end

      # People who posted, liked or read posts created in the range, ranked by
      # posts, then reactions (likes and emoji reactions, one per post), then
      # reads. Limited to group members when filtered.
      def participants(topic_ids, limit:, offset:)
        DB
          .query(
            <<~SQL,
              WITH range_posts AS (
                SELECT p.id, p.topic_id, p.post_number, p.user_id
                FROM posts p
                WHERE p.topic_id IN (:topic_ids)
                  AND p.deleted_at IS NULL
                  AND p.post_type = :regular
                  AND p.created_at >= :start_date
                  AND p.created_at < :end_date
              ),
              posters AS (
                SELECT user_id, COUNT(*) AS n FROM range_posts GROUP BY user_id
              ),
              reactors AS (
                SELECT user_id, COUNT(DISTINCT post_id) AS n
                FROM (
                  SELECT pa.user_id, pa.post_id
                  FROM post_actions pa
                  JOIN posts p ON p.id = pa.post_id
                  WHERE p.topic_id IN (:topic_ids)
                    AND pa.post_action_type_id = :like
                    AND pa.deleted_at IS NULL
                    AND pa.created_at >= :start_date
                    AND pa.created_at < :end_date
                  #{reactions_sql}
                ) reactions
                GROUP BY user_id
              ),
              readers AS (
                SELECT pt.user_id, COUNT(*) AS n
                FROM post_timings pt
                JOIN range_posts rp ON rp.topic_id = pt.topic_id AND rp.post_number = pt.post_number
                GROUP BY pt.user_id
              ),
              people AS (
                SELECT user_id FROM posters
                UNION
                SELECT user_id FROM reactors
                UNION
                SELECT user_id FROM readers
              )
              SELECT
                u.id,
                u.username,
                u.name,
                u.uploaded_avatar_id,
                COALESCE(po.n, 0) AS posts,
                COALESCE(re_.n, 0) AS reactions,
                COALESCE(re.n, 0) AS reads,
                COUNT(*) OVER () AS total
              FROM people
              JOIN users u ON u.id = people.user_id
              LEFT JOIN posters po ON po.user_id = u.id
              LEFT JOIN reactors re_ ON re_.user_id = u.id
              LEFT JOIN readers re ON re.user_id = u.id
              WHERE u.id > 0
                AND u.active
                #{@group_id ? "AND u.id IN (SELECT user_id FROM group_users WHERE group_id = :group_id)" : ""}
              ORDER BY posts DESC, reactions DESC, reads DESC, u.username_lower
              LIMIT :limit OFFSET :offset
            SQL
            topic_ids: topic_ids,
            regular: Post.types[:regular],
            like: PostActionType::LIKE_POST_ACTION_ID,
            start_date: @start_date,
            end_date: @end_date,
            group_id: @group_id,
            limit: limit,
            offset: offset,
          )
          .map do |row|
            {
              id: row.id,
              username: row.username,
              name: row.name,
              avatar_template: User.avatar_template(row.username, row.uploaded_avatar_id),
              posts: row.posts,
              reactions: row.reactions,
              reads: row.reads,
              total: row.total,
            }
          end
      end

      private

      # Rolls topic activity up to each concept and its ancestors, keeps the
      # LIMIT most active innermost concepts (those without active children)
      # by the selected metric, and returns them with their ancestors.
      def most_active_concepts
        order = @metric == "posts" ? "cs.posts DESC, cs.views DESC" : "cs.views DESC, cs.posts DESC"
        # The planner badly overestimates the rollup joins, which triggers JIT
        # compilation that costs far more than the query itself (~500 ms of
        # ~700 ms on 100k topics). Without it the query takes ~190 ms.
        ActiveRecord::Base.transaction do
          DB.exec("SET LOCAL jit = off")
          most_active_concepts_query(order)
        end
      end

      def most_active_concepts_query(order)
        DB
          .query_hash(
            <<~SQL,
          WITH RECURSIVE lineage(concept_id, ancestor_id, depth) AS (
            SELECT id, id, 0 FROM inferred_concepts WHERE status <> :retired
            UNION ALL
            SELECT l.concept_id, c.parent_id, l.depth + 1
            FROM lineage l
            JOIN inferred_concepts c ON c.id = l.ancestor_id
            JOIN inferred_concepts p ON p.id = c.parent_id AND p.status <> :retired
            WHERE l.depth < #{Hierarchy::MAX_WALK_DEPTH}
          ),
          #{topic_metrics_ctes},
          concept_topics AS (
            SELECT DISTINCT l.ancestor_id AS concept_id, ict.topic_id
            FROM topic_metrics tm
            JOIN inferred_concept_topics ict ON ict.topic_id = tm.id
            JOIN lineage l ON l.concept_id = ict.inferred_concept_id
          ),
          concept_stats AS (
            SELECT
              ct.concept_id,
              COUNT(*) AS topic_count,
              SUM(tm.views) AS views,
              SUM(tm.posts) AS posts,
              SUM(tm.classified) AS classified,
              SUM(tm.positive) AS positive,
              SUM(tm.negative) AS negative
            FROM concept_topics ct
            JOIN topic_metrics tm ON tm.id = ct.topic_id
            GROUP BY ct.concept_id
            HAVING SUM(tm.views) > 0 OR SUM(tm.posts) > 0
          ),
          top_innermost AS (
            SELECT cs.concept_id
            FROM concept_stats cs
            WHERE NOT EXISTS (
              SELECT 1
              FROM concept_stats child
              JOIN inferred_concepts c ON c.id = child.concept_id
              WHERE c.parent_id = cs.concept_id
            )
            ORDER BY #{order}, cs.topic_count DESC, cs.concept_id
            LIMIT :limit
          ),
          kept AS (
            SELECT DISTINCT l.ancestor_id AS concept_id
            FROM top_innermost t
            JOIN lineage l ON l.concept_id = t.concept_id
          )
          SELECT
            c.id,
            c.name,
            c.slug,
            c.parent_id,
            cs.topic_count,
            cs.views,
            cs.posts,
            cs.classified,
            cs.positive,
            cs.negative
          FROM kept
          JOIN concept_stats cs ON cs.concept_id = kept.concept_id
          JOIN inferred_concepts c ON c.id = kept.concept_id
        SQL
            **metric_params,
            retired: InferredConcept.statuses[:retired],
            limit: LIMIT,
          )
          .map do |row|
            row.symbolize_keys.transform_values { |v| v.is_a?(BigDecimal) ? v.to_i : v }
          end
      end

      def ancestry(concept_id, concepts)
        ids = []
        current = concept_id
        while current && concepts.key?(current) && ids.exclude?(current) &&
                ids.size < Hierarchy::MAX_WALK_DEPTH
          ids << current
          current = concepts[current][:parent_id]
        end
        ids
      end

      def category_ids
        @category_ids
      end

      # Starts from activity in the range (indexed by date) rather than from every
      # topic that has a concept, so cost follows the size of the date range.
      # Ends with a `topic_metrics` CTE of the visible topics with activity.
      def topic_metrics_ctes(subtree: false)
        <<~SQL
          range_posts AS (
            SELECT p.id, p.topic_id, p.post_number, p.user_id
            FROM posts p
            WHERE p.deleted_at IS NULL
              AND p.post_type = :regular
              AND p.user_id > 0
              AND p.created_at >= :start_date
              AND p.created_at < :end_date
          ),
          members AS (
            SELECT user_id FROM group_users WHERE group_id = :group_id
          ),
          views AS (
            #{views_sql}
          ),
          post_stats AS (
            SELECT
              rp.topic_id,
              COUNT(*) AS posts,
              COUNT(cr.id) AS classified,
              COUNT(*) FILTER (WHERE (cr.classification->>'positive')::float > :threshold) AS positive,
              COUNT(*) FILTER (WHERE (cr.classification->>'negative')::float > :threshold) AS negative
            FROM range_posts rp
            LEFT JOIN classification_results cr
              ON cr.target_type = 'Post' AND cr.target_id = rp.id AND cr.model_used = :model
            #{@group_id ? "WHERE rp.user_id IN (SELECT user_id FROM members)" : ""}
            GROUP BY rp.topic_id
          ),
          active AS (
            SELECT topic_id FROM views
            UNION
            SELECT topic_id FROM post_stats
          ),
          topic_metrics AS (
              SELECT
                t.id,
                t.title,
                t.slug,
                COALESCE(v.views, 0) AS views,
                COALESCE(ps.posts, 0) AS posts,
                COALESCE(ps.classified, 0) AS classified,
                COALESCE(ps.positive, 0) AS positive,
                COALESCE(ps.negative, 0) AS negative
              FROM active a
              JOIN topics t ON t.id = a.topic_id
              LEFT JOIN views v ON v.topic_id = t.id
              LEFT JOIN post_stats ps ON ps.topic_id = t.id
              WHERE t.deleted_at IS NULL
                AND t.archetype = :archetype
                AND t.category_id IN (:visible_category_ids)
                -- Shared drafts are unpublished and have their own access rules.
                AND NOT EXISTS (SELECT 1 FROM shared_drafts sd WHERE sd.topic_id = t.id)
                #{category_ids.present? ? "AND t.category_id IN (:category_ids)" : ""}
                AND EXISTS (SELECT 1 FROM inferred_concept_topics ict WHERE ict.topic_id = t.id)
              #{subtree ? "AND EXISTS (SELECT 1 FROM inferred_concept_topics ict WHERE ict.topic_id = t.id AND ict.inferred_concept_id IN (SELECT id FROM subtree))" : ""}
          )
        SQL
      end

      def metric_params
        {
          archetype: Archetype.default,
          regular: Post.types[:regular],
          start_date: @start_date,
          end_date: @end_date,
          group_id: @group_id,
          category_ids: category_ids,
          visible_category_ids: Category.secured(@guardian).pluck(:id),
          threshold: DiscourseAi::Sentiment::Constants::SENTIMENT_THRESHOLD,
          model: DiscourseAi::Sentiment::PostClassification.active_model_name_for(:sentiment),
        }
      end

      # Topic activity for the topics of one concept and its (non-retired)
      # descendants.
      def topic_metrics(subtree_of:)
        DB.query(
          <<~SQL,
          WITH RECURSIVE subtree(id) AS (
            SELECT id FROM inferred_concepts WHERE id = :concept_id AND status <> :retired
            UNION
            SELECT c.id
            FROM inferred_concepts c
            JOIN subtree ON c.parent_id = subtree.id
            WHERE c.status <> :retired
          ),
          #{topic_metrics_ctes(subtree: true)}
          SELECT * FROM topic_metrics
        SQL
          **metric_params,
          concept_id: subtree_of,
          retired: InferredConcept.statuses[:retired],
        )
      end

      def reactions_sql
        return "" if !reactions_enabled?

        <<~SQL
          UNION
          SELECT ru.user_id, ru.post_id
          FROM posts p
          JOIN discourse_reactions_reactions r ON r.post_id = p.id
          JOIN discourse_reactions_reaction_users ru ON ru.reaction_id = r.id
          WHERE p.topic_id IN (:topic_ids)
            AND ru.created_at >= :start_date
            AND ru.created_at < :end_date
        SQL
      end

      def reactions_enabled?
        defined?(DiscourseReactions::ReactionUser) &&
          SiteSetting.respond_to?(:discourse_reactions_enabled) &&
          SiteSetting.discourse_reactions_enabled
      end

      def views_sql
        if @group_id
          <<~SQL
            SELECT pt.topic_id, COUNT(*) AS views
            FROM post_timings pt
            JOIN range_posts rp ON rp.topic_id = pt.topic_id AND rp.post_number = pt.post_number
            WHERE pt.user_id IN (SELECT user_id FROM members)
            GROUP BY pt.topic_id
          SQL
        else
          <<~SQL
            SELECT tvs.topic_id, SUM(tvs.logged_in_views) AS views
            FROM topic_view_stats tvs
            WHERE tvs.viewed_at >= :start_date::date AND tvs.viewed_at <= :end_date::date
            GROUP BY tvs.topic_id
          SQL
        end
      end

      # Embedding neighbours between the shown concepts, leaving out ancestors,
      # descendants and siblings (the nesting already shows those).
      def neighbors(concepts)
        return [] if !DiscourseAi::Embeddings.enabled?

        vector_def = EmbeddingDefinition.find_by(id: SiteSetting.ai_embeddings_selected_model)
        return [] if vector_def.nil?

        return [] if concepts.size < 2

        table = DiscourseAi::Embeddings::Schema::INFERRED_CONCEPTS_TABLE
        compute_neighbors(concepts, vector_def, table)
      end

      def compute_neighbors(concepts, vector_def, table)
        dims = vector_def.dimensions.to_i
        pairs =
          DB.query(
            <<~SQL,
              SELECT
                a.inferred_concept_id AS a,
                b.inferred_concept_id AS b,
                1 - (a.embeddings::halfvec(#{dims}) <=> b.embeddings::halfvec(#{dims})) AS similarity
              FROM #{table} a
              JOIN #{table} b
                ON b.model_id = a.model_id
                AND b.strategy_id = a.strategy_id
                AND b.inferred_concept_id > a.inferred_concept_id
              WHERE a.model_id = :model_id
                AND a.strategy_id = :strategy_id
                AND a.inferred_concept_id IN (:ids)
                AND b.inferred_concept_id IN (:ids)
                AND 1 - (a.embeddings::halfvec(#{dims}) <=> b.embeddings::halfvec(#{dims})) >= :min
            SQL
            ids: concepts.keys,
            model_id: vector_def.id,
            strategy_id: vector_def.strategy_id,
            min: NEIGHBOR_MIN_SIMILARITY,
          )

        counts = Hash.new(0)
        pairs
          .reject do |pair|
            ancestry(pair.a, concepts).include?(pair.b) ||
              ancestry(pair.b, concepts).include?(pair.a) ||
              concepts[pair.a][:parent_id] == concepts[pair.b][:parent_id]
          end
          .sort_by { |pair| -pair.similarity.to_f }
          .filter_map do |pair|
            next if counts[pair.a] >= MAX_NEIGHBORS_PER_CONCEPT
            next if counts[pair.b] >= MAX_NEIGHBORS_PER_CONCEPT
            counts[pair.a] += 1
            counts[pair.b] += 1
            { a: pair.a, b: pair.b, similarity: pair.similarity.to_f.round(3) }
          end
      rescue PG::Error => e
        Rails.logger.error("Error #{e} loading concept neighbours for the activity map")
        []
      end
    end
  end
end
