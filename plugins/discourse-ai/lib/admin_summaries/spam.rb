# frozen_string_literal: true

module DiscourseAi
  module AdminSummaries
    # Moderation › Spam: whether AI spam detection runs and what it caught in
    # the last 7 days.
    class Spam < ::AdminFeatureSummaries::Base
      TAB_URL = "/admin/features/moderation/spam/ai-spam-detection"
      TOOLTIPS = %i[false_positives false_negatives].freeze

      def as_json(*)
        settings = AiModerationSetting.spam
        has_model = settings&.llm_model_id.present? || settings&.decision_model_id.present?
        stats = DiscourseAi::AiModeration::SpamReport.generate(min_date: 1.week.ago)

        {
          status: status(has_model),
          numbers: [{ heading: t("spam.last_7_days"), items: numbers(stats) }],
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

      # The counts link to the review queue filtered for the scanner's flags
      # once it has flagged something.
      def numbers(stats)
        flagger =
          stats.scanned_count.to_i > 0 &&
            DiscourseAi::AiModeration::SpamScanner.flagging_user&.username
        urls = flagger ? review_urls(flagger) : {}

        %i[scanned_count spam_detected false_positives false_negatives].map do |name|
          {
            label: t("spam.#{name}"),
            value: stats.public_send(name).to_i,
            url: urls.fetch(name, TAB_URL),
            tooltip: (t("spam.tooltips.#{name}") if TOOLTIPS.include?(name)),
          }.compact
        end
      end

      def review_urls(flagger)
        {
          spam_detected: "/review?flagged_by=#{flagger}&status=all&sort_order=created_at",
          false_positives: "/review?flagged_by=#{flagger}&status=rejected&sort_order=created_at",
          false_negatives:
            "/review?status=approved&sort_order=created_at&additional_filters=#{{ ai_spam_false_negative: true }.to_json}&order=created&score_type=#{ReviewableScore.types[:spam]}",
        }
      end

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
