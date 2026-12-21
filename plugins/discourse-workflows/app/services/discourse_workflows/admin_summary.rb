# frozen_string_literal: true

module DiscourseWorkflows
  # The stats above the Workflows page's cards: the last 7 days of executions
  # of all workflows, the same numbers as each workflow's own stats.
  class AdminSummary < ::AdminFeatureSummaries::Base
    EXECUTIONS_URL = "/admin/features/workflow-executions/executions"

    def as_json(*)
      return { numbers: [] } if !SiteSetting.enable_discourse_workflows

      stats = Stats::Summary.call(guardian:, params: {})[:stats]

      {
        numbers: [
          {
            heading: t("workflows.last_7_days"),
            items: [
              { label: t("workflows.executions"), value: stats[:total], url: EXECUTIONS_URL },
              { label: t("workflows.failed"), value: stats[:failed] },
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
