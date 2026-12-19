# frozen_string_literal: true

module DiscourseAi
  module AdminSummaries
    # Moderation › Spam: whether AI spam detection runs and what it caught in
    # the last 7 days.
    class Spam < ::AdminFeatureSummaries::Base
      TAB_URL = "/admin/features/moderation/spam/ai-spam-detection"

      def as_json(*)
        settings = AiModerationSetting.spam
        has_model = settings&.llm_model_id.present? || settings&.decision_model_id.present?
        stats = DiscourseAi::AiModeration::SpamReport.generate(min_date: 1.week.ago)

        {
          status: status(has_model),
          numbers: [
            {
              heading: t("spam.last_7_days"),
              items:
                %i[scanned_count spam_detected false_positives false_negatives].map do |name|
                  { label: t("spam.#{name}"), value: stats.public_send(name).to_i, url: TAB_URL }
                end,
            },
          ],
          checklist: [
            { label: t("spam.steps.choose_model"), complete: has_model, url: TAB_URL },
            {
              label: t("spam.steps.enable"),
              complete: SiteSetting.ai_spam_detection_enabled,
              url: TAB_URL,
            },
          ],
        }
      end

      private

      def status(has_model)
        if SiteSetting.ai_spam_detection_enabled
          { state: "on", label: t("spam.status.on") }
        elsif !has_model
          { state: "needs_setup", label: t("spam.status.needs_model") }
        else
          { state: "off", label: t("spam.status.off") }
        end
      end
    end
  end
end
