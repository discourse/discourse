# frozen_string_literal: true

module Reports
  class Read
    MAX_RANGE_DAYS = 366

    class Failure < StandardError
      attr_reader :code

      def initialize(code)
        @code = code
        super(code.to_s)
      end
    end

    def self.call(
      guardian:,
      report_type:,
      start_date: nil,
      end_date: nil,
      facets: nil,
      filters: {},
      limit: nil,
      cache: false,
      include_related_items: false
    )
      guardian.ensure_is_staff!
      guardian.ensure_is_admin! if cache
      ensure_visible!(guardian, report_type)

      end_date ||= Date.current
      start_date ||= end_date - Report.default_days
      if start_date > end_date || (end_date - start_date).to_i >= MAX_RANGE_DAYS
        raise Failure.new(:report_date_range)
      end

      options = {
        guardian:,
        start_date: start_date.beginning_of_day,
        end_date: end_date.end_of_day,
        facets: facets&.map(&:to_sym),
        filters:
          filters
            .transform_values { |value| value.is_a?(Array) ? value.map(&:to_s) : value.to_s }
            .with_indifferent_access,
        limit:,
        include_related_items:,
        wrap_exceptions_in_test: true,
      }
      payload = Report.find_cached(report_type, options) if cache
      unless payload
        report = Report.find(report_type, options)
        raise Failure.new(:report_not_found) unless report
        Report.cache(report) if cache && report.error.blank?
        payload = report.as_json
      end

      error = payload[:error] || payload["error"]
      if error.present?
        raise Failure.new(error.to_s == "timeout" ? :report_timeout : :report_failed)
      end

      payload
    end

    def self.ensure_visible!(guardian, report_type)
      unless Reports::ListQuery.call(guardian:).any? { |report| report[:type] == report_type }
        raise Failure.new(:report_not_found)
      end
    end
  end
end
