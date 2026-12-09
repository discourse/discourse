# frozen_string_literal: true

module Reports::MemberOnboarding
  extend ActiveSupport::Concern

  class_methods do
    def report_member_onboarding(report)
      counts =
        ::MemberOnboarding::Reporting.summary(
          start_date: report.start_date,
          end_date: report.end_date,
        )

      report.modes = [Report::MODES[:table]]
      report.totals_for_sample = false
      report.labels = [
        {
          type: :text,
          property: :activity,
          title: I18n.t("reports.member_onboarding.labels.activity"),
        },
        {
          type: :number,
          property: :count,
          title: I18n.t("reports.member_onboarding.labels.members"),
        },
      ]
      report.data =
        ::MemberOnboarding::Reporting::METRICS.map do |metric|
          { activity: I18n.t("reports.member_onboarding.metrics.#{metric}"), count: counts[metric] }
        end
    end

    def report_member_onboarding_items(report)
      counts =
        ::MemberOnboarding::Reporting.item_counts(
          start_date: report.start_date,
          end_date: report.end_date,
        )
      ids = ::MemberOnboarding::Checklist.load.items.map(&:id) | counts.keys
      items = ::MemberOnboarding::Item.where(id: ids).index_by(&:id)

      report.modes = [Report::MODES[:table]]
      report.totals_for_sample = false
      report.labels = [
        {
          type: :text,
          property: :item,
          title: I18n.t("reports.member_onboarding_items.labels.item"),
        },
        {
          type: :number,
          property: :clicked_count,
          title: I18n.t("reports.member_onboarding_items.labels.clicked"),
        },
        {
          type: :number,
          property: :completed_count,
          title: I18n.t("reports.member_onboarding_items.labels.completed"),
        },
      ]
      report.data =
        ids.map do |id|
          {
            item: items[id]&.resolved("title") || id.to_s,
            clicked_count: counts[id]&.clicked || 0,
            completed_count: counts[id]&.completed || 0,
          }
        end
    end
  end
end
