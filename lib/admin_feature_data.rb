# frozen_string_literal: true

# Spike: what the new admin navigation needs from the server beyond the admin
# bundle: the features and tabs plugins declare in config/admin_features.yml
# (camelCased, each naming its plugin; redirects as declared, see
# AdminRedirects), the features whose Overview moderators see, and each tab's
# settings by level. Staff load it on their
# first admin page (GET /admin/features/registry.json) instead of every page
# preloading it.
module AdminFeatureData
  def self.as_json
    plugins = Discourse.plugins_sorted_by_name(enabled_only: false)
    {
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
