# frozen_string_literal: true

# Spike: what the new admin navigation needs from the server: core's map
# (config/admin_features.yml, see AdminFeatures), the features and tabs
# plugins declare in theirs (camelCased, each naming its plugin; redirects as
# declared, see AdminRedirects), the features whose Overview moderators see,
# and each tab's settings by level. An admin page's first load carries it
# (AdminNavigationPreload); otherwise staff load it on their first admin page
# (GET /admin/features/registry.json).
module AdminFeatureData
  def self.as_json
    plugins = Discourse.plugins_sorted_by_name(enabled_only: false)
    {
      "adminIa" => AdminFeatures.core_json,
      "adminFeatures" =>
        {
          features: plugins.flat_map { declared(_1, :features, :item) },
          tabs: plugins.flat_map { declared(_1, :tabs, :tab) },
        }.deep_transform_keys { _1.to_s.camelize(:lower) }
          .merge(
            "redirects" => AdminRedirects.plugin_entries(plugins),
            "moderatorOverviews" => AdminFeatureSummaries.moderator_features,
          ),
      "adminTabSettings" => SiteSetting.admin_tab_settings,
    }
  end

  def self.declared(plugin, kind, key)
    (plugin.admin_features[kind] || []).map do |entry|
      entry.merge(key => { plugin: plugin.name }.merge(entry[key]))
    end
  end
  private_class_method :declared
end
