# frozen_string_literal: true

class Admin::ReportsController < Admin::StaffController
  REPORTS_LIMIT = 50

  def index
    reports = Reports::ListQuery.call(guardian: guardian)
    reports = with_dashboard_state(reports) if lists_dashboard_state?
    render_json_dump(reports: reports)
  end

  def bulk
    reports = []

    hijack do
      params[:reports].each do |report_type, report_params|
        raise Discourse::NotFound unless Report::VALID_TYPE_REGEX.match?(report_type)

        args = parse_params(report_params)
        args[:guardian] = guardian

        report = nil
        report = Report.find_cached(report_type, args) if report_params[:cache]

        if Report.hidden?(report_type, guardian: guardian)
          report = Report._get(report_type, args)
          report.error = :not_found
        end

        if report
          reports << report
        else
          report = Report.find(report_type, args)

          Report.cache(report) if report_params[:cache] && report

          if report.blank?
            report = Report._get(report_type, args)
            report.error = :not_found
          end

          reports << report
        end
      end

      render_json_dump(reports: reports)
    end
  end

  def show
    report_type = params[:type]

    raise Discourse::NotFound unless Report::VALID_TYPE_REGEX.match?(report_type)
    raise Discourse::NotFound if Report.hidden?(report_type, guardian: guardian)

    args = parse_params(params)
    args[:guardian] = guardian

    report = nil
    report = Report.find_cached(report_type, args) if params[:cache]

    return render_json_dump(report: report) if report

    hijack do
      report = Report.find(report_type, args)

      raise Discourse::NotFound if report.blank?

      Report.cache(report) if params[:cache]

      render_json_dump(report: report)
    end
  end

  private

  # The new admin navigation's Reports list adds and removes reports from the
  # dashboard, which only admins can change.
  def lists_dashboard_state?
    guardian.is_admin? && UpcomingChanges.enabled_for_user?(:admin_new_navigation, current_user)
  end

  # Whether each report is on the dashboard, or can be added to it.
  def with_dashboard_state(reports)
    mounted =
      AdminDashboardReport
        .where(source: AdminDashboard::Reports::CoreReportProvider.source_name)
        .pluck(:identifier)
        .to_set
    excluded = Report.dashboard_excluded_report_types

    reports.map do |report|
      report.merge(
        dashboard_mounted: mounted.include?(report[:type]),
        dashboard_mountable: excluded.exclude?(report[:type]),
      )
    end
  end

  def parse_params(report_params)
    begin
      start_date =
        (
          if report_params[:start_date].present?
            Time.parse(report_params[:start_date]).to_date
          else
            1.day.ago
          end
        ).beginning_of_day
      end_date =
        (
          if report_params[:end_date].present?
            Time.parse(report_params[:end_date]).to_date
          else
            start_date + 30.days
          end
        ).end_of_day
    rescue ArgumentError => e
      raise Discourse::InvalidParameters.new(e.message)
    end

    facets = nil
    facets = report_params[:facets].map { |s| s.to_s.to_sym } if Array === report_params[:facets]

    limit = fetch_limit_from_params(params: report_params, default: nil, max: REPORTS_LIMIT)

    filters = nil
    filters = report_params[:filters] if report_params.has_key?(:filters)

    include_related_items =
      ActiveModel::Type::Boolean.new.cast(report_params[:include_related_items])

    {
      start_date: start_date,
      end_date: end_date,
      filters: filters,
      facets: facets,
      limit: limit,
      include_related_items: include_related_items,
    }
  end
end
