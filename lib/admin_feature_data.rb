# frozen_string_literal: true

# Spike: what the new admin navigation needs from the server: core's map
# (config/admin_features.yml, see AdminFeatures), the features and tabs
# plugins declare in theirs (camelCased, each naming its plugin; redirects as
# declared, see AdminRedirects), the features whose Overview moderators see,
# and each tab's settings by level. An admin page's first load carries it
# (AdminNavigationPreload); otherwise staff load it on their first admin page
# (GET /admin/features/registry.json).
#
# Resolved per user: moderators get only the features and tabs they can use
# (`moderator`, or an Overview whose summary they see).
module AdminFeatureData
  def self.as_json(guardian = nil)
    data = full_json
    guardian.nil? || guardian.is_admin? ? data : for_moderators(data)
  end

  def self.full_json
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

  def self.for_moderators(data)
    plugin_data = data["adminFeatures"]
    overviews = plugin_data["moderatorOverviews"]
    moderator_tab = ->(item_id, tab) do
      tab["overview"] ? overviews.include?(item_id) : tab["moderator"]
    end
    plugin_tabs = plugin_data["tabs"].select { _1["tab"]["moderator"] }
    features = ->(list) do
      list.filter_map do |feature|
        item = feature["item"]
        tabs = (feature["tabs"] || []).select { moderator_tab.(item["id"], _1) }
        if item["moderator"] || tabs.any? || plugin_tabs.any? { _1["item"] == item["id"] }
          feature.merge("tabs" => tabs)
        end
      end
    end

    data.merge(
      "adminIa" => data["adminIa"].merge("features" => features.(data["adminIa"]["features"])),
      "adminFeatures" =>
        plugin_data.merge("features" => features.(plugin_data["features"]), "tabs" => plugin_tabs),
    )
  end

  def self.declared(plugin, kind, key)
    (plugin.admin_features[kind] || []).map do |entry|
      entry.merge(key => { plugin: plugin.name }.merge(entry[key]))
    end
  end
  private_class_method :full_json, :for_moderators, :declared
end
