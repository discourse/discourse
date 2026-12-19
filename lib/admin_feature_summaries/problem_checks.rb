# frozen_string_literal: true

module AdminFeatureSummaries
  # Advanced › Problem checks: how many problems need attention, by priority,
  # as of the checks' last run. Moderators see it read-only (PM post 100).
  class ProblemChecks < Base
    TAB_URL = "/admin/features/advanced/problem-checks"

    def self.moderator? = true

    def as_json(*)
      counts = AdminNotice.problem.group(:priority).count
      high = counts.fetch("high", 0)
      low = counts.fetch("low", 0)

      {
        status:
          if (high + low).zero?
            { state: "on", label: t("problem_checks.status.clear") }
          else
            { state: "error", label: t("problem_checks.status.problems", count: high + low) }
          end,
        numbers: [
          {
            heading: t("problem_checks.problems"),
            items: [
              { label: t("problem_checks.high"), value: high, url: "#{TAB_URL}/problems" },
              { label: t("problem_checks.low"), value: low, url: "#{TAB_URL}/problems" },
            ],
          },
        ],
      }
    end
  end
end
