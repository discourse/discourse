# frozen_string_literal: true

module DiscourseAi
  module InferredConcepts
    class TopicsFilter
      class << self
        def register(plugin)
          %w[concept concepts].each do |filter_key|
            plugin.add_filter_custom_filter(filter_key) do |scope, values, _guardian|
              filter_by_concepts(scope, values) if enabled?
            end
          end

          plugin.register_modifier(:topics_filter_options) do |results, _guardian|
            results << filter_option if enabled?
            results
          end
        end

        def enabled?
          SiteSetting.discourse_ai_enabled && SiteSetting.inferred_concepts_enabled
        end

        def filter_option
          {
            name: "concept:",
            alias: "concepts:",
            description: I18n.t("discourse_ai.concepts.filter.description"),
            priority: 1,
            type: "concept",
            delimiters: [
              { name: ",", description: I18n.t("discourse_ai.concepts.filter.concepts_any") },
              { name: "+", description: I18n.t("discourse_ai.concepts.filter.concepts_all") },
            ],
            prefixes: [
              { name: "-", description: I18n.t("discourse_ai.concepts.filter.exclude_concept") },
            ],
          }
        end

        def filter_by_concepts(scope, values)
          Array(values).each do |raw_value|
            value = raw_value.to_s.strip
            next if value.blank?

            terms, require_all = parse_value(value)
            return scope.none if terms.empty?

            ids_by_term = resolve_concept_ids_by_term(terms)

            if require_all
              return scope.none if terms.any? { |term| ids_by_term[term].blank? }

              terms.each do |term|
                scope =
                  scope.where(
                    "EXISTS (SELECT 1 FROM inferred_concept_topics ict WHERE ict.topic_id = topics.id AND ict.inferred_concept_id IN (?))",
                    ids_by_term[term],
                  )
              end
            else
              ids = ids_by_term.values.flatten.uniq
              return scope.none if ids.empty?

              scope =
                scope.where(
                  id: InferredConceptTopic.where(inferred_concept_id: ids).select(:topic_id),
                )
            end
          end

          scope
        end

        private

        def parse_value(value)
          if (value.start_with?('"') && value.end_with?('"')) ||
               (value.start_with?("'") && value.end_with?("'"))
            term = value[1...-1].strip.downcase
            return term.present? ? [term] : [], true
          end

          return [], false if value.include?("+") && value.include?(",")

          require_all = value.include?("+")
          terms =
            value
              .split(require_all ? "+" : ",")
              .map { |part| strip_quotes(part).strip.downcase }
              .compact_blank
              .uniq

          [terms, require_all]
        end

        def strip_quotes(value)
          if (value.start_with?('"') && value.end_with?('"')) ||
               (value.start_with?("'") && value.end_with?("'"))
            value[1...-1]
          else
            value
          end
        end

        def resolve_concept_ids_by_term(terms)
          rows =
            InferredConcept
              .where.not(status: :retired)
              .where(
                "lower(slug) IN (:terms) OR lower(name) IN (:terms) OR EXISTS (SELECT 1 FROM unnest(aliases) AS alias WHERE lower(alias) IN (:terms))",
                terms: terms,
              )
              .pluck(:id, :slug, :name, :aliases)

          ids_by_term = Hash.new { |hash, key| hash[key] = [] }

          rows.each do |id, slug, name, aliases|
            slug_down = slug&.downcase
            name_down = name&.downcase
            alias_downs = Array(aliases).map(&:downcase)

            terms.each do |term|
              if slug_down == term || name_down == term || alias_downs.include?(term)
                ids_by_term[term] << id
              end
            end
          end

          ids_by_term
        end
      end
    end
  end
end
