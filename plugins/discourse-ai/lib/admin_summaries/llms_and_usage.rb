# frozen_string_literal: true

module DiscourseAi
  module AdminSummaries
    # AI › LLMs & usage: whether AI can run (AI on, an LLM to run it) and how
    # much it ran in the last 30 days.
    class LlmsAndUsage < ::AdminFeatureSummaries::Base
      TAB_URL = "/admin/features/ai/llms-and-usage"

      def as_json(*)
        llms = LlmModel.count
        calls = AiApiAuditLog.where("created_at > ?", 30.days.ago)

        {
          status: status(llms),
          numbers: [
            {
              heading: t("llms_and_usage.last_30_days"),
              items: [
                { label: t("llms_and_usage.llms"), value: llms, url: "#{TAB_URL}/models" },
                { label: t("llms_and_usage.requests"), value: calls.count, url: "#{TAB_URL}/logs" },
                {
                  label: t("llms_and_usage.tokens"),
                  value: calls.sum("COALESCE(request_tokens, 0) + COALESCE(response_tokens, 0)"),
                  url: "#{TAB_URL}/usage",
                },
              ],
            },
          ],
          checklist: [
            {
              label: t("llms_and_usage.steps.add_llm"),
              complete: llms.positive?,
              url: "#{TAB_URL}/models",
            },
            {
              label: t("llms_and_usage.steps.enable"),
              complete: SiteSetting.discourse_ai_enabled,
              url: "#{TAB_URL}/settings",
            },
          ],
        }
      end

      private

      def status(llms)
        if !SiteSetting.discourse_ai_enabled
          { state: "off", label: t("llms_and_usage.status.off") }
        elsif llms.zero?
          { state: "needs_setup", label: t("llms_and_usage.status.needs_llm") }
        else
          { state: "on", label: t("llms_and_usage.status.on") }
        end
      end
    end
  end
end
