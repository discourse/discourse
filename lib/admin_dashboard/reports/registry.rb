# frozen_string_literal: true

module AdminDashboard
  module Reports
    class Registry
      CORE_PROVIDERS = [CoreReportProvider].freeze

      def self.providers
        providers = DiscoursePluginRegistry.admin_dashboard_report_sources
        # Plugin registrations survive Rails reloads, but their provider classes do not.
        if Rails.application.config.enable_reloading
          providers = providers.map { |provider| provider.name&.constantize || provider }
        end
        CORE_PROVIDERS + providers
      end

      def self.provider_for(source_name)
        providers.find { |klass| klass.source_name.to_s == source_name.to_s }
      end

      def self.dispatch_per_source(items)
        items
          .group_by { |item| item[:source] }
          .each_with_object({}) do |(source, group), result|
            provider = provider_for(source)
            next if provider.nil?

            result[source] = yield(provider, group)
          end
      end
    end
  end
end
