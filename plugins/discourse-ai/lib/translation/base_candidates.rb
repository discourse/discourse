# frozen_string_literal: true

module DiscourseAi
  module Translation
    class BaseCandidates
      CACHE_TTL = 1.hour

      def self.summarize_progress(target_type, eligible_sql)
        sql = <<~SQL
          WITH supported(base) AS MATERIALIZED (
            SELECT DISTINCT split_part(lower(replace(locale, '-', '_')), '_', 1)
            FROM unnest(string_to_array(:supported_locales, '|')) configured(locale)
            WHERE locale <> ''
          ),
          eligible AS MATERIALIZED (
            SELECT candidates.id,
                   split_part(lower(replace(candidates.locale, '-', '_')), '_', 1) AS source_base,
                   CASE
                     WHEN candidates.locale IS NULL OR sc.total = 0 THEN NULL
                     WHEN src.base IS NOT NULL THEN sc.total - 1
                     ELSE sc.total
                   END AS required_count
            FROM (#{eligible_sql}) candidates
            CROSS JOIN (SELECT COUNT(*) AS total FROM supported) sc
            LEFT JOIN supported src
              ON src.base = split_part(lower(replace(candidates.locale, '-', '_')), '_', 1)
          ),
          fully_localized AS (
            SELECT e.id
            FROM eligible e
            JOIN #{target_type}_localizations l ON l.#{target_type}_id = e.id
            JOIN supported s ON s.base = split_part(lower(replace(l.locale, '-', '_')), '_', 1)
            WHERE e.required_count > 0 AND s.base <> e.source_base
            GROUP BY e.id, e.required_count
            HAVING COUNT(DISTINCT s.base) = e.required_count
          )
          SELECT COUNT(*) AS total_count,
                 COUNT(*) FILTER (WHERE required_count = 0) +
                   (SELECT COUNT(*) FROM fully_localized) AS translated_count,
                 COUNT(*) FILTER (WHERE source_base IS NULL) AS needs_language_detection_count
          FROM eligible
        SQL

        result =
          DB.query(
            sql,
            supported_locales: SiteSetting.content_localization_supported_locales.to_s,
          ).first

        {
          target_type:,
          total_count: result.total_count,
          translated_count: result.translated_count,
          needs_language_detection_count: result.needs_language_detection_count,
        }
      end

      private_class_method :summarize_progress

      private

      # ModelType that are eligible for translation based on site settings
      # @return [ActiveRecord::Relation] the ActiveRecord relation of the candidates
      def self.get
        raise NotImplementedError
      end

      def self.total_and_with_locale_count
        DB.query_single(<<~SQL)
          WITH eligible AS (
            #{get.to_sql}
          ),
          total_count AS (
            SELECT COUNT(*) AS count FROM eligible
          ),
          done_count AS (
            SELECT COUNT(DISTINCT e.id)
            FROM eligible e
            WHERE e.locale IS NOT NULL
          )
          SELECT t.count AS total, d.count AS done
          FROM total_count t, done_count d
        SQL
      end
    end
  end
end
