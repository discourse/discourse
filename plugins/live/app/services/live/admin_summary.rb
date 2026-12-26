# frozen_string_literal: true

module Live
  # Spaces › Live's Overview: whether Live is on, its rooms, and the last 7
  # days of sessions (the numbers the Reports tab breaks down).
  class AdminSummary < ::AdminFeatureSummaries::Base
    TAB_URL = "/admin/features/spaces/live"
    ENABLE_URL = "/admin/features/site/updates/upcoming-changes?changeNamesFilter=live_enabled"

    def as_json(*)
      sessions = Live::Session.where("joined_at >= ?", 7.days.ago)
      average = sessions.average(Arel.sql(AdminStatsController::DURATION_SQL)).to_f.round

      {
        status:
          (
            if SiteSetting.live_enabled
              { state: "on", label: t("live.status.on") }
            else
              { state: "off", label: t("live.status.off") }
            end
          ),
        checklist: [
          { label: t("live.steps.enable"), complete: SiteSetting.live_enabled, url: ENABLE_URL },
        ],
        numbers: [
          {
            heading: t("live.last_7_days"),
            items: [
              { label: t("live.rooms"), value: Live::Room.count, url: "#{TAB_URL}/live-rooms" },
              { label: t("live.sessions"), value: sessions.count, url: "#{TAB_URL}/reports" },
              {
                label: t("live.people"),
                value: sessions.distinct.count(:user_id),
                url: "#{TAB_URL}/reports",
              },
              {
                label: t("live.average_length"),
                value: average,
                formatted: AgeWords.distance_of_time_in_words(0, average),
              },
            ],
          },
        ],
      }
    end
  end
end
