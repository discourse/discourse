# frozen_string_literal: true

module Jobs
  class LocalizeTags < ::Jobs::Base
    cluster_concurrency 1
    sidekiq_options retry: false

    def execute(args)
      return if !DiscourseAi::Translation.enabled?

      unless DiscourseAi::Translation.credits_available_for_tag_localization?
        Rails.logger.info(
          "Translation skipped for tags: insufficient credits. Will resume when credits reset.",
        )
        return
      end

      limit = args[:limit]
      raise Discourse::InvalidParameters.new(:limit) if limit.nil?
      return if limit <= 0

      short_text_llm_model =
        find_llm_model_for_agent(SiteSetting.ai_translation_short_text_translator_agent)
      return if short_text_llm_model.blank?

      locales = SiteSetting.content_localization_supported_locales.split("|")
      force = args[:force] || false

      tags = DiscourseAi::Translation::TagCandidates.get.where.not(locale: nil)
      tags = needing_localization(tags, locales) if !force
      tags = tags.where(id: args[:tag_id]) if args[:tag_id].present?
      # load once, the cleanup below changes which tags match the filter
      tags = tags.order(:id).limit(limit).to_a
      return if tags.empty?

      # we remove localizations in locales that match the tag's locale
      TagLocalization
        .joins("INNER JOIN tags ON tags.id = tag_localizations.tag_id")
        .where(tag_id: tags.map(&:id))
        .where("tag_localizations.locale = tags.locale")
        .delete_all

      tags.each do |tag|
        existing_locales = TagLocalization.where(tag_id: tag.id).pluck(:locale)
        target_locales = force ? locales : locales - existing_locales
        target_locales.each do |locale|
          next if LocaleNormalizer.is_same?(locale, tag.locale)

          begin
            DiscourseAi::Translation::TagLocalizer.localize(
              tag,
              locale,
              short_text_llm_model:,
              fields: args[:fields],
            )
          rescue FinalDestination::SSRFDetector::LookupFailedError
            # do nothing, there are too many sporadic lookup failures
          rescue => e
            DiscourseAi::Translation::VerboseLogger.log(
              "Failed to translate tag #{tag.id} to #{locale}: #{e.message}\n\n#{e.backtrace[0..3].join("\n")}",
            )
          end
        end
      end
    end

    private

    # filter before the limit, so done tags do not use up the hourly batch
    def needing_localization(tags, locales)
      tags.where(<<~SQL, locales:)
        EXISTS (
          SELECT 1
          FROM tag_localizations own
          WHERE own.tag_id = tags.id AND own.locale = tags.locale
        )
        OR EXISTS (
          SELECT 1
          FROM UNNEST(ARRAY[:locales]::text[]) AS target(locale)
          WHERE SPLIT_PART(LOWER(REPLACE(target.locale, '-', '_')), '_', 1) <>
                SPLIT_PART(LOWER(REPLACE(tags.locale, '-', '_')), '_', 1)
            AND NOT EXISTS (
              SELECT 1
              FROM tag_localizations tl
              WHERE tl.tag_id = tags.id AND tl.locale = target.locale
            )
        )
      SQL
    end

    def find_llm_model_for_agent(agent_id)
      return nil if agent_id.blank?

      agent_klass = AiAgent.find_by_id_from_cache(agent_id)
      return nil if agent_klass.blank?

      DiscourseAi::Translation::BaseTranslator.preferred_llm_model(agent_klass)
    end
  end
end
