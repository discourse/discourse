# frozen_string_literal: true

module DiscourseAi
  module InferredConcepts
    # Lets admins mount the concept activity map on the admin dashboard.
    # The identifier carries the preset filters as a query string, e.g.
    # "default" or "category=4&group=12&metric=posts". The date range comes
    # from the dashboard.
    class ActivityDashboardProvider < ::AdminDashboard::Reports::SourceProvider
      SOURCE_NAME = "ai_concept_activity"
      DEFAULT_IDENTIFIER = "default"
      FILTER_KEYS = %w[category include_subcategories group metric limit].freeze
      CACHE_TTL = 10.minutes

      def self.source_name
        SOURCE_NAME
      end

      def self.label
        I18n.t("discourse_ai.concepts.activity_report.dashboard_label")
      end

      def self.resolve_many(identifiers, guardian:)
        return {} if !guardian&.is_admin? || !TopicsFilter.enabled?

        identifiers.each_with_object({}) do |identifier, hash|
          filters = parse(identifier)
          hash[identifier.to_s] = build_resolved(identifier.to_s, filters) if filters
        end
      end

      def self.list_all(search: nil, after: nil, limit: nil)
        return [] if !TopicsFilter.enabled?

        resolved = build_resolved(DEFAULT_IDENTIFIER, {})
        return [] if search.present? && !resolved.title.downcase.include?(search.to_s.downcase)
        seek([resolved], after: after, limit: limit)
      end

      def self.fetch_many(identifiers, guardian:, filters: {})
        return {} if !guardian&.is_admin? || !TopicsFilter.enabled?

        dates = filters.respond_to?(:with_indifferent_access) ? filters.with_indifferent_access : {}
        end_date = parse_date(dates[:end_date])&.end_of_day || Time.zone.now
        start_date = parse_date(dates[:start_date])&.beginning_of_day || (end_date - 28.days)

        identifiers.each_with_object({}) do |identifier, hash|
          preset = parse(identifier)
          next if preset.nil?

          # Category visibility can differ between admins, so cache per user.
          cache_key =
            "ai_concept_activity_card:#{guardian.user.id}:#{identifier}:#{start_date.to_date}:#{end_date.to_date}"
          hash[identifier.to_s] = Discourse
            .cache
            .fetch(cache_key, expires_in: CACHE_TTL) do
              data =
                ActivityMap.new(
                  start_date: start_date,
                  end_date: end_date,
                  guardian: guardian,
                  category_ids:
                    ActivityReport.category_ids(
                      preset["category"]&.to_i,
                      preset["include_subcategories"] == "true",
                    ),
                  group_id: preset["group"],
                  metric: ActivityReport.metric_from(preset["metric"]),
                  limit: ActivityReport.limit_from(preset["limit"]),
                ).call
              data.merge(
                metric: ActivityReport.metric_from(preset["metric"]),
                filters: report_filters(preset),
                empty: data[:concepts].blank?,
              )
            end
        end
      end

      # Returns the preset filters, or nil when the identifier isn't valid.
      def self.parse(identifier)
        identifier = identifier.to_s
        return {} if identifier == DEFAULT_IDENTIFIER

        filters = Rack::Utils.parse_query(identifier)
        return nil if filters.empty? || (filters.keys - FILTER_KEYS).any?
        return nil if filters.values.any? { |value| !value.is_a?(String) || value.blank? }
        return nil if filters["category"] && !Category.exists?(id: filters["category"].to_i)
        return nil if filters["group"] && !Group.exists?(id: filters["group"].to_i)
        return nil if filters["metric"] && ActivityReport::METRICS.exclude?(filters["metric"])
        return nil if filters["limit"] && ActivityReport::LIMITS.exclude?(filters["limit"].to_i)
        filters
      end

      # Builds an identifier from report filters, keeping only what's set.
      def self.identifier_for(filters)
        preset =
          FILTER_KEYS.each_with_object({}) do |key, hash|
            value = filters[key] || filters[key.to_sym]
            next if value.blank? || value.to_s == "false"
            next if key == "metric" && value.to_s == ActivityReport::METRICS.first
            next if key == "limit" && value.to_i == ActivityMap::DEFAULT_LIMIT
            hash[key] = value.to_s
          end
        preset.empty? ? DEFAULT_IDENTIFIER : Rack::Utils.build_query(preset.sort.to_h)
      end

      def self.report_filters(preset)
        preset.transform_values { |value| value =~ /\A\d+\z/ ? value.to_i : value }
      end

      def self.build_resolved(identifier, preset)
        details = []
        details << Category.find_by(id: preset["category"].to_i)&.name if preset["category"]
        details << Group.find_by(id: preset["group"].to_i)&.name if preset["group"]
        if preset["metric"]
          details << I18n.t("discourse_ai.concepts.activity_report.metrics.#{preset["metric"]}")
        end
        title = I18n.t("reports.#{ActivityReport::TYPE}.title")
        title = "#{title}: #{details.compact.join(", ")}" if details.compact.any?

        query = preset.empty? ? "" : "?filters=#{CGI.escape(report_filters(preset).to_json)}"
        ::AdminDashboard::Reports::ResolvedReport.new(
          source: SOURCE_NAME,
          identifier: identifier,
          title: title,
          description: I18n.t("reports.#{ActivityReport::TYPE}.description"),
          label: label,
          url: "#{Discourse.base_path}/admin/reports/#{ActivityReport::TYPE}#{query}",
        )
      end

      def self.parse_date(value)
        Time.zone.parse(value.to_s) if value.present?
      rescue ArgumentError
        nil
      end
    end
  end
end
