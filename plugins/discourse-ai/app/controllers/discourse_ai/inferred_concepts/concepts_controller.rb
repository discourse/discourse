# frozen_string_literal: true

module DiscourseAi
  module InferredConcepts
    class ConceptsController < ::ApplicationController
      requires_plugin DiscourseAi::PLUGIN_NAME

      DEFAULT_LIMIT = 10
      MAX_LIMIT = 20
      MAX_QUERY_LENGTH = 100

      def search
        raise Discourse::NotFound unless SiteSetting.inferred_concepts_enabled

        limit = params[:limit].to_i
        limit = DEFAULT_LIMIT if limit <= 0
        limit = limit.clamp(1, MAX_LIMIT)

        q = params[:q].to_s.strip.first(MAX_QUERY_LENGTH)

        visible_counts =
          InferredConceptTopic
            .joins(:topic)
            .where(topics: { deleted_at: nil, visible: true, archetype: Archetype.default })
            .merge(Topic.secured(guardian))
            .group(:inferred_concept_id)
            .select("inferred_concept_id, COUNT(*) AS cnt")

        scope =
          InferredConcept.active.joins(
            "LEFT JOIN (#{visible_counts.to_sql}) vc ON vc.inferred_concept_id = inferred_concepts.id",
          )

        if q.present?
          escaped = ActiveRecord::Base.sanitize_sql_like(q)
          pattern = "%#{escaped}%"
          prefix_pattern = "#{escaped}%"
          downcased = q.downcase

          scope =
            scope.where(
              "inferred_concepts.name ILIKE :pattern OR inferred_concepts.slug ILIKE :pattern OR EXISTS (SELECT 1 FROM unnest(inferred_concepts.aliases) AS alias WHERE alias ILIKE :pattern)",
              pattern: pattern,
            ).order(
              Arel.sql(
                ActiveRecord::Base.sanitize_sql_array(
                  [
                    "CASE WHEN lower(inferred_concepts.slug) = ? OR lower(inferred_concepts.name) = ? THEN 0 WHEN inferred_concepts.slug ILIKE ? OR inferred_concepts.name ILIKE ? THEN 1 ELSE 2 END ASC, COALESCE(vc.cnt, 0) DESC, lower(inferred_concepts.name) ASC",
                    downcased,
                    downcased,
                    prefix_pattern,
                    prefix_pattern,
                  ],
                ),
              ),
            )
        else
          scope =
            scope.order(Arel.sql("COALESCE(vc.cnt, 0) DESC, lower(inferred_concepts.name) ASC"))
        end

        concepts =
          scope.select(
            "inferred_concepts.id, inferred_concepts.name, inferred_concepts.slug, COALESCE(vc.cnt, 0) AS topics_count",
          ).limit(limit)

        render json: {
                 results:
                   concepts.map do |concept|
                     {
                       id: concept.id,
                       name: concept.name,
                       slug: concept.slug,
                       count: concept.topics_count.to_i,
                     }
                   end,
               }
      end
    end
  end
end
