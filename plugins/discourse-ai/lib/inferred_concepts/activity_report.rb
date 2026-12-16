# frozen_string_literal: true

module DiscourseAi
  module InferredConcepts
    # The concept activity map as an admin report (/admin/reports/concept_activity),
    # alongside the sentiment reports, plus a source for the admin dashboard so
    # the map can be mounted there with preset filters.
    class ActivityReport
      TYPE = "concept_activity"
      METRICS = %w[views posts].freeze
      LIMITS = [25, 50, 100, 200].freeze

      def self.register!(plugin)
        # The block runs in the context of Report, so names are fully qualified.
        # Admin only for now. It's also offered on the admin dashboard through
        # ActivityDashboardProvider (with filter presets), not as a core report.
        plugin.add_report(TYPE, admin_only: true, exclude_from_dashboard: true) do |report|
          report.modes = [TYPE.to_sym]

          category_id, include_subcategories = report.add_category_filter
          group_id = report.filters[:group].presence
          report.add_filter("group", type: "group", default: group_id)
          metric =
            DiscourseAi::InferredConcepts::ActivityReport.metric_from(report.filters[:metric])
          report.add_filter(
            "metric",
            type: "list",
            default: metric,
            choices:
              DiscourseAi::InferredConcepts::ActivityReport::METRICS.map do |id|
                { id: id, name: I18n.t("discourse_ai.concepts.activity_report.metrics.#{id}") }
              end,
            allow_any: false,
            auto_insert_none_item: false,
          )

          limit = DiscourseAi::InferredConcepts::ActivityReport.limit_from(report.filters[:limit])
          report.add_filter(
            "limit",
            type: "list",
            default: limit,
            choices:
              DiscourseAi::InferredConcepts::ActivityReport::LIMITS.map do |value|
                {
                  id: value,
                  name: I18n.t("discourse_ai.concepts.activity_report.limit", count: value),
                }
              end,
            allow_any: false,
            auto_insert_none_item: false,
          )

          report.data =
            if DiscourseAi::InferredConcepts::TopicsFilter.enabled?
              DiscourseAi::InferredConcepts::ActivityMap
                .new(
                  start_date: report.start_date,
                  end_date: report.end_date,
                  guardian: report.guardian || Guardian.new(report.current_user),
                  category_ids:
                    DiscourseAi::InferredConcepts::ActivityReport.category_ids(
                      category_id,
                      include_subcategories,
                    ),
                  group_id: group_id,
                  metric: metric,
                  limit: limit,
                )
                .call
                .merge(metric: metric)
            else
              { concepts: [], total_concepts: 0, neighbors: [], group_views: false, metric: metric }
            end
        end
      end

      def self.limit_from(value)
        LIMITS.include?(value.to_i) ? value.to_i : ActivityMap::DEFAULT_LIMIT
      end

      def self.metric_from(value)
        METRICS.include?(value.to_s) ? value.to_s : METRICS.first
      end

      def self.category_ids(category_id, include_subcategories)
        return [] if category_id.blank?
        return [category_id] if !include_subcategories

        Category.subcategory_ids(category_id)
      end
    end
  end
end
