# frozen_string_literal: true

module DiscourseDataExplorer
  class DestroyQuery
    include Service::Base

    policy :can_destroy_query

    transaction do
      model :query
      step :hide_query
      step :unmount_dashboard_report
    end

    private

    def can_destroy_query(guardian:)
      guardian.is_admin?
    end

    def fetch_query(params:)
      Query.visible.lock.find_by(id: params.id)
    end

    def hide_query(query:)
      query.update!(hidden: true)
    end

    def unmount_dashboard_report(query:)
      ::AdminDashboard::Reports::Mounter.unmount(
        source: AdminDashboardReportProvider::SOURCE_NAME,
        identifier: query.id.to_s,
      )
    end
  end
end
