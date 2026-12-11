# frozen_string_literal: true

module DiscourseAi
  module InferredConcepts
    # Aggregates topic activity per concept for the admin activity map.
    #
    # - views: topic_view_stats in the date range, or, when a group is given,
    #   post_timings by group members on posts created in the range
    # - posts: posts created in the range (by group members when a group is given)
    # - sentiment: posts above the sentiment threshold for the active model
    #
    # Topics count towards their concepts and all of the concepts' ancestors.
    class ActivityMap
      MAX_TOP_TOPICS = 5
      NEIGHBOR_MIN_SIMILARITY = 0.25
      MAX_NEIGHBORS_PER_CONCEPT = 3

      def initialize(start_date:, end_date:, category_ids: [], group_id: nil)
        @start_date = start_date
        @end_date = end_date
        @category_ids = Array(category_ids).map(&:to_i).reject(&:zero?)
        @group_id = group_id.presence&.to_i
      end

      def call
        concepts =
          InferredConcept
            .where.not(status: :retired)
            .pluck(:id, :name, :slug, :parent_id)
            .to_h { |id, name, slug, parent_id| [id, { id:, name:, slug:, parent_id: }] }

        topics = topic_metrics.index_by(&:id)
        topic_ids_by_concept = Hash.new { |hash, key| hash[key] = Set.new }

        InferredConceptTopic
          .where(topic_id: topics.keys, inferred_concept_id: concepts.keys)
          .pluck(:inferred_concept_id, :topic_id)
          .each do |concept_id, topic_id|
            ancestry(concept_id, concepts).each { |id| topic_ids_by_concept[id] << topic_id }
          end

        rows =
          topic_ids_by_concept.filter_map do |concept_id, topic_ids|
            concept_topics = topic_ids.map { |id| topics[id] }
            row =
              concepts[concept_id].merge(
                topic_count: concept_topics.size,
                views: concept_topics.sum(&:views),
                posts: concept_topics.sum(&:posts),
                classified: concept_topics.sum(&:classified),
                positive: concept_topics.sum(&:positive),
                negative: concept_topics.sum(&:negative),
                top_topic_ids: {
                  views: top_ids(concept_topics, :views),
                  posts: top_ids(concept_topics, :posts),
                },
              )
            row if row[:views] > 0 || row[:posts] > 0
          end

        top_ids = rows.flat_map { |row| row[:top_topic_ids].values.flatten }.uniq

        {
          concepts: rows,
          neighbors: neighbors(rows, concepts),
          topics:
            top_ids.map do |id|
              topic = topics[id]
              {
                id: id,
                title: topic.title,
                url: "#{Discourse.base_path}/t/#{topic.slug}/#{id}",
                views: topic.views,
                posts: topic.posts,
              }
            end,
          group_views: @group_id.present?,
        }
      end

      private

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

      def top_ids(topics, metric)
        topics
          .select { |topic| topic.public_send(metric) > 0 }
          .max_by(MAX_TOP_TOPICS) { |topic| topic.public_send(metric) }
          .map(&:id)
      end

      def category_ids
        return [] if @category_ids.empty?
        (@category_ids + Category.where(parent_category_id: @category_ids).pluck(:id)).uniq
      end

      def topic_metrics
        builder = DB.build(<<~SQL)
          WITH candidate_topics AS (
            SELECT t.id, t.title, t.slug
            FROM topics t
            /*where*/
          ),
          range_posts AS (
            SELECT p.id, p.topic_id, p.post_number, p.user_id
            FROM posts p
            JOIN candidate_topics ct ON ct.id = p.topic_id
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
            WHERE :group_id IS NULL OR rp.user_id IN (SELECT user_id FROM members)
            GROUP BY rp.topic_id
          )
          SELECT
            ct.id,
            ct.title,
            ct.slug,
            COALESCE(v.views, 0) AS views,
            COALESCE(ps.posts, 0) AS posts,
            COALESCE(ps.classified, 0) AS classified,
            COALESCE(ps.positive, 0) AS positive,
            COALESCE(ps.negative, 0) AS negative
          FROM candidate_topics ct
          LEFT JOIN views v ON v.topic_id = ct.id
          LEFT JOIN post_stats ps ON ps.topic_id = ct.id
          WHERE COALESCE(v.views, 0) > 0 OR COALESCE(ps.posts, 0) > 0
        SQL

        builder.where("t.deleted_at IS NULL")
        builder.where("t.archetype = :archetype")
        builder.where(
          "EXISTS (SELECT 1 FROM inferred_concept_topics ict WHERE ict.topic_id = t.id)",
        )
        builder.where("t.category_id IN (:category_ids)") if category_ids.present?

        builder.query(
          archetype: Archetype.default,
          regular: Post.types[:regular],
          start_date: @start_date,
          end_date: @end_date,
          group_id: @group_id,
          category_ids: category_ids,
          threshold: DiscourseAi::Sentiment::Constants::SENTIMENT_THRESHOLD,
          model: DiscourseAi::Sentiment::PostClassification.active_model_name_for(:sentiment),
        )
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
            SELECT tvs.topic_id, SUM(tvs.anonymous_views + tvs.logged_in_views) AS views
            FROM topic_view_stats tvs
            JOIN candidate_topics ct ON ct.id = tvs.topic_id
            WHERE tvs.viewed_at >= :start_date::date AND tvs.viewed_at <= :end_date::date
            GROUP BY tvs.topic_id
          SQL
        end
      end

      # Embedding neighbours among concepts with activity, leaving out
      # ancestors, descendants and siblings (the nesting already shows those).
      def neighbors(rows, concepts)
        return [] if !DiscourseAi::Embeddings.enabled?

        vector_def = EmbeddingDefinition.find_by(id: SiteSetting.ai_embeddings_selected_model)
        return [] if vector_def.nil?

        ids = rows.map { |row| row[:id] }
        return [] if ids.size < 2

        dims = vector_def.dimensions.to_i
        table = DiscourseAi::Embeddings::Schema::INFERRED_CONCEPTS_TABLE
        pairs = DB.query(<<~SQL, ids:, model_id: vector_def.id, strategy_id: vector_def.strategy_id)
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
        SQL

        lineage = ids.index_with { |id| ancestry(id, concepts) }
        counts = Hash.new(0)

        pairs
          .select { |pair| pair.similarity.to_f >= NEIGHBOR_MIN_SIMILARITY }
          .reject do |pair|
            lineage[pair.a].include?(pair.b) || lineage[pair.b].include?(pair.a) ||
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
