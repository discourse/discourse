# frozen_string_literal: true

module DiscourseWorkflows
  # Workflows › Workflows' Overview: whether workflows run, how many there
  # are, and the last 7 days of executions (the same numbers as each
  # workflow's stats).
  class AdminSummary < ::AdminFeatureSummaries::Base
    FEATURES_URL = "/admin/features"

    def as_json(*)
      stats = Stats::Summary.call(guardian:, params: {})[:stats] || {}

      {
        status:
          (
            if SiteSetting.enable_discourse_workflows
              { state: "on", label: t("workflows.status.on") }
            else
              { state: "off", label: t("workflows.status.off") }
            end
          ),
        numbers: [
          {
            heading: t("workflows.last_7_days"),
            items: [
              {
                label: t("workflows.workflows"),
                value: Workflow.count,
                url: "#{FEATURES_URL}/workflow-list/workflows",
              },
              {
                label: t("workflows.executions"),
                value: stats[:total].to_i,
                url: "#{FEATURES_URL}/workflow-executions/executions",
              },
              {
                label: t("workflows.failed"),
                value: stats[:failed].to_i,
                url: "#{FEATURES_URL}/workflow-executions/executions",
              },
              {
                label: t("workflows.failure_rate"),
                value: stats[:failure_rate],
                formatted: stats[:failure_rate],
              },
              {
                label: t("workflows.average_duration"),
                value: stats[:avg_duration],
                formatted: stats[:avg_duration],
              },
            ],
          },
        ],
      }
    end
  end
end
