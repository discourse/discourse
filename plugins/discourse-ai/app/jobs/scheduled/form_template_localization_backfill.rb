# frozen_string_literal: true

module Jobs
  class FormTemplateLocalizationBackfill < ::Jobs::Scheduled
    every 1.hour
    cluster_concurrency 1

    CURSOR_KEY = "discourse_ai:form_template_localization_backfill_cursor"

    def execute(args)
      translation = DiscourseAi::Translation
      localizer = translation::FormTemplateLocalizer
      return if !localizer.enabled? || !translation.backfill_enabled?(target: FormTemplate)
      model =
        translation.llm_model_for_agent(SiteSetting.ai_translation_short_text_translator_agent)
      return if !model || !LlmCreditAllocation.credits_available?(model)

      last_id, last_locale = JSON.parse(Discourse.redis.get(CURSOR_KEY) || '[0, ""]')
      remaining = SiteSetting.ai_translation_backfill_hourly_rate
      locales = translation.locales.sort

      FormTemplate
        .where.not(locale: nil)
        .where("id >= ?", last_id)
        .includes(:localizations)
        .find_each(batch_size: 100) do |form|
          next if form.locale.blank?

          service = FormTemplateTranslations.new(form)
          localizations = form.localizations.index_by(&:locale)

          locales.each do |locale|
            next if form.id == last_id && locale <= last_locale
            next if LocaleNormalizer.is_same?(form.locale, locale)
            next if !localizer.pending?(service, localizations[locale], model:)

            Jobs.enqueue(:localize_form_template, form_template_id: form.id, locale:)
            remaining -= 1
            if remaining.zero?
              Discourse.redis.set(CURSOR_KEY, JSON.generate([form.id, locale]))
              return nil
            end
          end
        end

      Discourse.redis.del(CURSOR_KEY)
    end
  end
end
