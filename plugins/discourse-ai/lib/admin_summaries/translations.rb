# frozen_string_literal: true

module DiscourseAi
  module AdminSummaries
    # Site › Localization: whether AI translation runs and how much of the
    # content it has translated into every language (cached progress, as on
    # the AI translation tab).
    class Translations < ::AdminFeatureSummaries::Base
      TAB_URL = "/admin/features/site/localization"

      def as_json(*)
        targets =
          if DiscourseAi::Translation.enabled?
            DiscourseAi::Translation::Progress.fetch.with_indifferent_access[:targets]
          end

        {
          status:,
          numbers:
            (
              if targets.present?
                [{ heading: t("translations.translated"), items: progress(targets) }]
              else
                []
              end
            ),
          checklist: [
            {
              label: t("translations.steps.languages"),
              complete: SiteSetting.content_localization_supported_locales.present?,
              url: "#{TAB_URL}/languages",
            },
            {
              label: t("translations.steps.model"),
              complete: DiscourseAi::Translation.has_llm_model?,
              url: "#{TAB_URL}/ai-translation",
            },
            {
              label: t("translations.steps.enable"),
              complete: SiteSetting.ai_translation_enabled,
              url: "#{TAB_URL}/ai-translation",
            },
          ],
        }
      end

      private

      def status
        locales = SiteSetting.content_localization_supported_locales.split("|")
        if locales.empty?
          { state: "needs_setup", label: t("translations.status.no_languages") }
        elsif !SiteSetting.ai_translation_enabled
          { state: "off", label: t("translations.status.off") }
        elsif !DiscourseAi::Translation.has_llm_model?
          { state: "needs_setup", label: t("translations.status.no_model") }
        else
          { state: "on", label: t("translations.status.on", count: locales.size) }
        end
      end

      def progress(targets)
        targets.map do |target|
          total = target[:total_count].to_i
          percent = total.zero? ? 100 : (target[:translated_count].to_i * 100 / total)
          {
            label: t("translations.targets.#{target[:target_type]}"),
            value: percent,
            formatted: "#{percent}%",
            url: "#{TAB_URL}/ai-translation",
          }
        end
      end
    end
  end
end
