# frozen_string_literal: true

module Jobs
  class LocalizeCategories < ::Jobs::Base
    cluster_concurrency 1
    sidekiq_options retry: false

    def execute(args)
      return if !DiscourseAi::Translation.enabled?

      unless DiscourseAi::Translation.credits_available_for_category_localization?
        Rails.logger.info(
          "Translation skipped for categories: insufficient credits. Will resume when credits reset.",
        )
        return
      end

      limit = args[:limit]
      raise Discourse::InvalidParameters.new(:limit) if limit.nil?
      return if limit <= 0

      short_text_llm_model =
        find_llm_model_for_agent(SiteSetting.ai_translation_short_text_translator_agent)
      post_raw_llm_model =
        find_llm_model_for_agent(SiteSetting.ai_translation_post_raw_translator_agent)
      return if short_text_llm_model.blank? && post_raw_llm_model.blank?

      locales = DiscourseAi::Translation.locales
      force = args[:force] || false

      categories = DiscourseAi::Translation::CategoryCandidates.get.where.not(locale: nil)
      categories = needing_localization(categories, locales) if !force
      categories = categories.where(id: args[:category_id]) if args[:category_id].present?
      categories = categories.order(:id).limit(limit)
      return if categories.empty?

      categories.each do |category|
        existing_descriptions =
          CategoryLocalization.where(category_id: category.id).pluck(:locale, :description).to_h

        fields_by_locale =
          if force
            locales.index_with(args[:fields])
          else
            missing_locales = locales - existing_descriptions.keys
            stale_locales = blank_description_locales(category, existing_descriptions, locales)
            missing_locales.index_with(args[:fields]).merge(
              stale_locales.index_with(%w[description]),
            )
          end

        fields_by_locale.each do |locale, fields|
          next if LocaleNormalizer.is_same?(locale, category.locale)

          begin
            DiscourseAi::Translation::CategoryLocalizer.localize(
              category,
              locale,
              short_text_llm_model:,
              post_raw_llm_model:,
              fields:,
            )
          rescue FinalDestination::SSRFDetector::LookupFailedError
            # do nothing, there are too many sporadic lookup failures
          rescue => e
            DiscourseAi::Translation::VerboseLogger.log(
              "Failed to translate category #{category.id} to #{locale}: #{e.message}\n\n#{e.backtrace[0..3].join("\n")}",
            )
          end
        end

        if existing_descriptions.key?(category.locale)
          CategoryLocalization.find_by(category_id: category.id, locale: category.locale).destroy
        end
      end
    end

    private

    # filter before the limit, so done categories do not use up the hourly batch
    def needing_localization(categories, locales)
      categories.where(<<~SQL, locales:, simple: Category.description_modes[:simple])
        EXISTS (
          SELECT 1
          FROM category_localizations own
          WHERE own.category_id = categories.id AND own.locale = categories.locale
        )
        OR EXISTS (
          SELECT 1
          FROM UNNEST(ARRAY[:locales]::text[]) AS target(locale)
          LEFT JOIN category_localizations cl
            ON cl.category_id = categories.id AND cl.locale = target.locale
          WHERE SPLIT_PART(LOWER(REPLACE(target.locale, '-', '_')), '_', 1) <>
                SPLIT_PART(LOWER(REPLACE(categories.locale, '-', '_')), '_', 1)
            AND (
              cl.id IS NULL
              OR (
                COALESCE(TRIM(cl.description), '') = ''
                AND COALESCE(
                  TRIM(
                    CASE
                      WHEN categories.description_mode = :simple THEN categories.simple_description
                      ELSE categories.description
                    END
                  ),
                  ''
                ) <> ''
              )
            )
        )
      SQL
    end

    def blank_description_locales(category, existing_descriptions, locales)
      blank_locales =
        existing_descriptions.filter_map do |locale, description|
          locale if description.blank? && locales.include?(locale)
        end
      return [] if blank_locales.empty?
      return [] if DiscourseAi::Translation::CategoryLocalizer.description_source(category).blank?

      blank_locales
    end

    def find_llm_model_for_agent(agent_id)
      return nil if agent_id.blank?

      agent_klass = AiAgent.find_by_id_from_cache(agent_id)
      return nil if agent_klass.blank?

      DiscourseAi::Translation::BaseTranslator.preferred_llm_model(agent_klass)
    end
  end
end
