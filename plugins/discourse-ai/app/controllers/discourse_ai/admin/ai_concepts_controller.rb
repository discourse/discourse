# frozen_string_literal: true

module DiscourseAi
  module Admin
    class AiConceptsController < ::Admin::AdminController
      requires_plugin PLUGIN_NAME

      DEFAULT_PER_PAGE = 50
      MAX_PER_PAGE = 200
      MAX_FILTER_LENGTH = 200
      TOPICS_LIMIT = 25
      RELATED_CONCEPTS_LIMIT = 10
      NEIGHBOR_CANDIDATES_LIMIT = 100

      def index
        scope = apply_status_filter(InferredConcept.all)
        scope = apply_text_filter(scope)

        total = scope.count
        page = [params[:page].to_i, 1].max
        per_page = params[:per_page].to_i
        per_page = DEFAULT_PER_PAGE if per_page <= 0
        per_page = per_page.clamp(1, MAX_PER_PAGE)
        offset = (page - 1) * per_page

        concepts = apply_ordering(scope).includes(:parent).offset(offset).limit(per_page).to_a

        raw_counts = InferredConcept.group(:status).count
        counts = {
          active: raw_counts["active"] || 0,
          candidate: raw_counts["candidate"] || 0,
          retired: raw_counts["retired"] || 0,
        }

        render json: {
                 ai_concepts: serialize_concepts(concepts),
                 meta: {
                   total: total,
                   page: page,
                   per_page: per_page,
                   has_more: offset + concepts.size < total,
                   counts: counts,
                   enabled: SiteSetting.inferred_concepts_enabled,
                   embeddings_enabled: DiscourseAi::Embeddings.enabled?,
                   posts_enabled: SiteSetting.inferred_concepts_daily_posts_limit > 0,
                   seed_status: DiscourseAi::InferredConcepts::Seeder.status,
                 },
               }
      end

      # Details for one concept on the concept activity report: top topics and
      # participants under the report's filters.
      def activity
        params.require(:concept_id)
        end_date = parse_date(params[:end_date])&.end_of_day || Time.zone.now
        start_date = parse_date(params[:start_date])&.beginning_of_day || (end_date - 28.days)
        raise Discourse::InvalidParameters.new(:start_date) if start_date >= end_date

        map =
          DiscourseAi::InferredConcepts::ActivityMap.new(
            start_date: start_date,
            end_date: end_date,
            guardian: guardian,
            category_ids:
              DiscourseAi::InferredConcepts::ActivityReport.category_ids(
                params[:category].presence&.to_i,
                params[:include_subcategories].to_s == "true",
              ),
            group_id: params[:group],
          )

        render json:
                 map.concept_details(
                   params[:concept_id],
                   participants_offset: params[:participants_offset],
                   participants_limit: params[:participants_limit],
                 )
      end

      def tree
        concepts =
          InferredConcept
            .where.not(status: :retired)
            .order(:id)
            .select(:id, :name, :slug, :status, :aliases, :parent_id)
            .to_a
        ids = concepts.map(&:id)
        topics_counts =
          InferredConceptTopic.where(inferred_concept_id: ids).group(:inferred_concept_id).count
        posts_counts =
          InferredConceptPost.where(inferred_concept_id: ids).group(:inferred_concept_id).count
        usage_counts = ids.index_with { |id| (topics_counts[id] || 0) + (posts_counts[id] || 0) }

        render json: {
                 nodes:
                   concepts.map do |concept|
                     {
                       id: concept.id,
                       name: concept.name,
                       slug: concept.slug,
                       status: concept.status,
                       aliases: Array(concept.aliases),
                       parent_id: concept.parent_id,
                       topics_count: topics_counts[concept.id] || 0,
                       usage_count: usage_counts[concept.id],
                       usage_inversion:
                         concept.parent_id.present? && usage_counts.key?(concept.parent_id) &&
                           DiscourseAi::InferredConcepts::Hierarchy.usage_inversion?(
                             concept_usage: usage_counts[concept.id],
                             parent_usage: usage_counts[concept.parent_id],
                           ),
                     }
                   end,
                 meta: {
                   max_depth: DiscourseAi::InferredConcepts::Hierarchy::MAX_AUTO_DEPTH,
                 },
               }
      end

      def show
        concept = InferredConcept.includes(:parent, :children).find(params[:id])

        visible_links_scope =
          DiscourseAi::InferredConcepts::TagPromoter.eligible_topic_links(
            concept,
            guardian: guardian,
          )

        topics_total = visible_links_scope.count

        topic_links =
          visible_links_scope
            .order(primary: :desc, relevance: :desc, created_at: :desc)
            .limit(TOPICS_LIMIT)
            .includes(:topic)
            .select { |link| guardian.can_see?(link.topic) }

        concepts_by_topic_id = load_concepts_by_topic_id(topic_links.map(&:topic_id))
        children = concept.children.order(:name).to_a
        child_ids = children.map(&:id)
        child_topics_counts =
          InferredConceptTopic
            .where(inferred_concept_id: child_ids)
            .group(:inferred_concept_id)
            .count

        render json: {
                 ai_concept: serialize_concept(concept),
                 ancestors: load_ancestors(concept),
                 max_depth: DiscourseAi::InferredConcepts::Hierarchy::MAX_AUTO_DEPTH,
                 topics_total: topics_total,
                 topics:
                   topic_links.map do |link|
                     {
                       id: link.topic.id,
                       title: link.topic.title,
                       url: link.topic.relative_url,
                       relevance: link.relevance,
                       primary: link.primary,
                       created_at: link.topic.created_at,
                       concepts: concepts_by_topic_id[link.topic_id] || [],
                     }
                   end,
                 children:
                   children.map do |child|
                     {
                       id: child.id,
                       name: child.name,
                       status: child.status,
                       topics_count: child_topics_counts[child.id] || 0,
                     }
                   end,
                 neighbor_concepts: load_neighbor_concepts(concept),
                 co_occurring_concepts: load_co_occurring_concepts(concept, visible_links_scope),
               }
      end

      def new
      end

      def edit
      end

      def create
        attrs = normalized_concept_params
        return if performed?

        concept = InferredConcept.new(attrs)

        if concept.save
          if !concept.retired? && DiscourseAi::Embeddings.enabled?
            Jobs.enqueue(
              :generate_embeddings,
              target_type: "InferredConcept",
              target_id: concept.id,
            )
          end

          StaffActionLogger.new(current_user).log_custom(
            "create_ai_concept",
            concept_id: concept.id,
            subject: concept.name,
          )

          render json: { ai_concept: serialize_concept(concept) }, status: :created
        else
          render_json_error(concept)
        end
      end

      def update
        concept = InferredConcept.find(params[:id])
        attrs = normalized_concept_params(existing_parent_id: concept.parent_id)
        return if performed?

        concept.assign_attributes(attrs)
        embedding_changed =
          concept.name_changed? || concept.description_changed? || concept.aliases_changed? ||
            concept.status_changed?

        if concept.save
          if concept.retired?
            DiscourseAi::Embeddings::Schema.delete_embeddings_for(concept)
          elsif embedding_changed && DiscourseAi::Embeddings.enabled?
            Jobs.enqueue(
              :generate_embeddings,
              target_type: "InferredConcept",
              target_id: concept.id,
            )
          end

          StaffActionLogger.new(current_user).log_custom(
            "update_ai_concept",
            concept_id: concept.id,
            subject: concept.name,
          )

          render json: {
                   ai_concept: serialize_concept(concept.reload),
                   ancestors: load_ancestors(concept),
                 }
        else
          render_json_error(concept)
        end
      end

      def destroy
        concept = InferredConcept.find(params[:id])
        concept_id = concept.id
        concept_name = concept.name

        concept.destroy!

        StaffActionLogger.new(current_user).log_custom(
          "delete_ai_concept",
          concept_id: concept_id,
          subject: concept_name,
        )

        head :no_content
      end

      def merge
        source = InferredConcept.find(params[:id])
        target = InferredConcept.find_by(id: params[:target_concept_id])

        if target.nil? || source.id == target.id || source.retired? || target.retired?
          return(
            render_json_error(I18n.t("discourse_ai.concepts.errors.invalid_merge"), status: 422)
          )
        end

        canonical =
          DiscourseAi::InferredConcepts::Merger.new.merge!(canonical: target, duplicates: [source])

        StaffActionLogger.new(current_user).log_custom(
          "merge_ai_concept",
          source_id: source.id,
          target_id: canonical.id,
          subject: "#{source.name} -> #{canonical.name}",
        )

        render json: { ai_concept: serialize_concept(canonical.reload) }
      end

      def promote_to_tag
        concept = InferredConcept.find(params[:id])

        result =
          DiscourseAi::InferredConcepts::TagPromoter.new.promote!(
            concept: concept,
            tag_name: params[:tag_name],
            tag_description: params[:tag_description],
            guardian: guardian,
          )

        StaffActionLogger.new(current_user).log_custom(
          "promote_ai_concept_to_tag",
          concept_id: concept.id,
          tag_id: result.tag.id,
          subject: "#{concept.name} -> #{result.tag.name}",
          eligible_topics_count: result.eligible_topics_count,
        )

        render json: {
                 tag: {
                   id: result.tag.id,
                   name: result.tag.name,
                   slug: result.tag.slug,
                   description: result.tag.description,
                   url: result.tag.url,
                 },
                 eligible_topics_count: result.eligible_topics_count,
               },
               status: :created
      rescue DiscourseAi::InferredConcepts::TagPromoter::InvalidTagError => e
        render_json_error(e.message, status: 422)
      end

      def curate
        unless SiteSetting.inferred_concepts_enabled && DiscourseAi::Embeddings.enabled?
          return(
            render_json_error(
              I18n.t("discourse_ai.concepts.errors.curation_unavailable"),
              status: 422,
            )
          )
        end

        RateLimiter.new(current_user, "curate-inferred-concepts", 1, 1.minute).performed!
        Jobs.enqueue(:curate_inferred_concepts)
        head :no_content
      end

      def seed
        unless SiteSetting.inferred_concepts_enabled && DiscourseAi::Embeddings.enabled?
          return(
            render_json_error(I18n.t("discourse_ai.concepts.errors.seed_unavailable"), status: 422)
          )
        end

        if DiscourseAi::InferredConcepts::Seeder.seeding?
          return(
            render_json_error(I18n.t("discourse_ai.concepts.errors.seed_in_progress"), status: 422)
          )
        end

        RateLimiter.new(current_user, "seed-inferred-concepts", 1, 5.minutes).performed!
        seed_status = DiscourseAi::InferredConcepts::Seeder.mark_queued!
        Jobs.enqueue(:seed_inferred_concepts, run_id: seed_status["run_id"])

        StaffActionLogger.new(current_user).log_custom("seed_ai_concepts")

        render json: { seed_status: seed_status }
      end

      private

      def parse_date(value)
        Time.zone.parse(value.to_s) if value.present?
      rescue ArgumentError
        raise Discourse::InvalidParameters.new(:date)
      end

      def apply_status_filter(scope)
        status = params[:status].to_s
        case status
        when "active", "candidate", "retired"
          scope.where(status: status)
        when "non_retired"
          scope.where.not(status: :retired)
        else
          scope
        end
      end

      def apply_text_filter(scope)
        query = params[:filter].to_s.strip.first(MAX_FILTER_LENGTH)
        return scope if query.blank?

        pattern = "%#{ActiveRecord::Base.sanitize_sql_like(query)}%"
        scope.where(
          "inferred_concepts.name ILIKE :pattern OR inferred_concepts.description ILIKE :pattern OR EXISTS (SELECT 1 FROM unnest(inferred_concepts.aliases) AS alias WHERE alias ILIKE :pattern)",
          pattern: pattern,
        )
      end

      def apply_ordering(scope)
        case params[:order].to_s
        when "name"
          scope.order(Arel.sql("lower(inferred_concepts.name) ASC, inferred_concepts.id ASC"))
        when "created_at"
          scope.order(created_at: :desc, id: :desc)
        else
          scope
            .joins(
              "LEFT JOIN (SELECT inferred_concept_id, COUNT(*) AS cnt FROM inferred_concept_topics GROUP BY inferred_concept_id) tc ON tc.inferred_concept_id = inferred_concepts.id",
            )
            .joins(
              "LEFT JOIN (SELECT inferred_concept_id, COUNT(*) AS cnt FROM inferred_concept_posts GROUP BY inferred_concept_id) pc ON pc.inferred_concept_id = inferred_concepts.id",
            )
            .order(
              Arel.sql(
                "(COALESCE(tc.cnt, 0) + COALESCE(pc.cnt, 0)) DESC, lower(inferred_concepts.name) ASC, inferred_concepts.id ASC",
              ),
            )
        end
      end

      def serialize_concepts(concepts)
        ids = concepts.map(&:id)
        topics_counts =
          InferredConceptTopic.where(inferred_concept_id: ids).group(:inferred_concept_id).count
        posts_counts =
          InferredConceptPost.where(inferred_concept_id: ids).group(:inferred_concept_id).count
        children_counts = InferredConcept.where(parent_id: ids).group(:parent_id).count

        ActiveModel::ArraySerializer.new(
          concepts,
          each_serializer: AdminInferredConceptSerializer,
          root: false,
          topics_counts: topics_counts,
          posts_counts: posts_counts,
          children_counts: children_counts,
        ).as_json
      end

      def serialize_concept(concept)
        serialize_concepts([concept]).first
      end

      def normalized_concept_params(existing_parent_id: nil)
        raw =
          params.require(:ai_concept).permit(:name, :description, :status, :parent_id, aliases: [])

        if raw[:status].present? && !InferredConcept.statuses.key?(raw[:status].to_s)
          render_json_error(I18n.t("discourse_ai.concepts.errors.invalid_status"), status: 422)
          return
        end

        if raw.key?(:parent_id)
          if raw[:parent_id].blank? || raw[:parent_id].to_i == 0
            raw[:parent_id] = nil
          else
            parent = InferredConcept.find_by(id: raw[:parent_id])
            if parent.nil? || (parent.retired? && parent.id != existing_parent_id)
              render_json_error(I18n.t("discourse_ai.concepts.errors.invalid_parent"), status: 422)
              return
            end
            raw[:parent_id] = parent.id
          end
        end

        raw
      end

      def load_ancestors(concept)
        DiscourseAi::InferredConcepts::Hierarchy.ancestors_for([concept.id])[concept.id] || []
      end

      def load_concepts_by_topic_id(topic_ids)
        return {} if topic_ids.blank?

        grouped = Hash.new { |h, k| h[k] = [] }

        InferredConceptTopic
          .where(topic_id: topic_ids)
          .joins(:inferred_concept)
          .where.not(inferred_concepts: { status: :retired })
          .includes(:inferred_concept)
          .order(primary: :desc, relevance: :desc, inferred_concept_id: :asc)
          .each do |link|
            grouped[link.topic_id] << {
              id: link.inferred_concept_id,
              name: link.inferred_concept.name,
              status: link.inferred_concept.status,
              primary: link.primary,
            }
          end

        grouped
      end

      def load_neighbor_concepts(concept)
        return [] unless DiscourseAi::Embeddings.enabled?

        vector_def = EmbeddingDefinition.find_by(id: SiteSetting.ai_embeddings_selected_model)
        return [] if vector_def.nil?

        dimensions = vector_def.dimensions.to_i
        table = DiscourseAi::Embeddings::Schema::INFERRED_CONCEPTS_TABLE
        statuses = [InferredConcept.statuses[:active], InferredConcept.statuses[:candidate]]

        rows =
          ActiveRecord::Base.transaction do
            DB.exec("SET LOCAL hnsw.iterative_scan = relaxed_order;")

            DB.query(
              <<~SQL,
                WITH target AS (
                  SELECT embeddings
                  FROM #{table}
                  WHERE inferred_concept_id = :concept_id
                    AND model_id = :model_id
                    AND strategy_id = :strategy_id
                  LIMIT 1
                ),
                candidates AS (
                  SELECT
                    c.id,
                    c.name,
                    c.status,
                    e.embeddings,
                    target.embeddings AS target_embeddings
                  FROM target
                  INNER JOIN #{table} e ON e.model_id = :model_id
                    AND e.strategy_id = :strategy_id
                    AND e.inferred_concept_id <> :concept_id
                  INNER JOIN inferred_concepts c ON c.id = e.inferred_concept_id
                  WHERE c.status IN (:statuses)
                  ORDER BY binary_quantize(e.embeddings)::bit(#{dimensions}) <~> binary_quantize(target.embeddings)::bit(#{dimensions})
                  LIMIT :candidates_limit
                )
                SELECT
                  id,
                  name,
                  status,
                  (1.0 - (embeddings::halfvec(#{dimensions}) <=> target_embeddings::halfvec(#{dimensions}))) AS similarity
                FROM candidates
                ORDER BY (embeddings::halfvec(#{dimensions}) <=> target_embeddings::halfvec(#{dimensions})) ASC, lower(name) ASC
                LIMIT :limit
              SQL
              concept_id: concept.id,
              model_id: vector_def.id,
              strategy_id: vector_def.strategy_id,
              statuses: statuses,
              candidates_limit: NEIGHBOR_CANDIDATES_LIMIT,
              limit: RELATED_CONCEPTS_LIMIT,
            )
          end

        rows.map do |row|
          similarity = row.similarity.to_f
          similarity = 0.0 unless similarity.finite?

          {
            id: row.id,
            name: row.name,
            status: InferredConcept.statuses.key(row.status) || row.status.to_s,
            similarity: similarity.clamp(0.0, 1.0).round(4),
          }
        end
      rescue PG::Error => e
        Rails.logger.error(
          "Error #{e} querying neighbor concepts for inferred concept #{concept.id}",
        )
        []
      end

      def load_co_occurring_concepts(concept, visible_links_scope)
        rows =
          InferredConceptTopic
            .joins(:inferred_concept)
            .where(topic_id: visible_links_scope.select(:topic_id))
            .where.not(inferred_concept_id: concept.id)
            .where.not(inferred_concepts: { status: :retired })
            .group("inferred_concepts.id", "inferred_concepts.name", "inferred_concepts.status")
            .order(
              Arel.sql(
                "COUNT(DISTINCT inferred_concept_topics.topic_id) DESC, lower(inferred_concepts.name) ASC",
              ),
            )
            .limit(RELATED_CONCEPTS_LIMIT)
            .pluck(
              "inferred_concepts.id",
              "inferred_concepts.name",
              "inferred_concepts.status",
              Arel.sql("COUNT(DISTINCT inferred_concept_topics.topic_id)"),
            )

        rows.map do |id, name, status, count|
          {
            id: id,
            name: name,
            status: InferredConcept.statuses.key(status) || status.to_s,
            shared_topics_count: count.to_i,
          }
        end
      end
    end
  end
end
