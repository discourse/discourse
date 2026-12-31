# frozen_string_literal: true

# What the new admin navigation needs from the server, resolved: core's map
# (config/admin_features.yml, see AdminFeatures) with the features and tabs
# plugins declare in theirs placed in it (each naming its plugin), the
# redirects of old URLs (core's in `adminIa`, plugins' as declared, see
# AdminRedirects), the features whose Overview moderators see, and each tab's
# settings by level. With the new navigation on, an admin page's first load
# carries it (AdminNavigationPreload); otherwise staff load it on their first
# admin page (GET /admin/features/registry.json).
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
    tab_settings = SiteSetting.admin_tab_settings
    declarations =
      {
        features: plugins.flat_map { declared(_1, :features, :item) },
        tabs: plugins.flat_map { declared(_1, :tabs, :tab) },
      }.deep_transform_keys { _1.to_s.camelize(:lower) }

    {
      "adminIa" => navigation(plugins, declarations, tab_settings),
      "adminFeatures" => {
        "redirects" => AdminRedirects.plugin_entries(plugins),
        "moderatorOverviews" => AdminFeatureSummaries.moderator_features,
        "pluginSwitches" => plugins.to_h { [_1.name, _1.enabled_site_setting] }.compact,
      },
      "adminTabSettings" => tab_settings,
    }
  end

  # The resolved map for admins. With no `declarations` it is core's alone,
  # as QUnit's fixture (tests/fixtures/admin-ia.json) has it.
  def self.navigation(
    plugins = Discourse.plugins_sorted_by_name(enabled_only: false),
    declarations = { "features" => [], "tabs" => [] },
    tab_settings = SiteSetting.admin_tab_settings
  )
    with_settings_plugins(placed(AdminFeatures.core_json, declarations, tab_settings), plugins)
  end

  # Core's features with plugins' features placed in their sections and
  # plugins' tabs in their features (`after`/`before` an id, else last); a
  # feature whose section doesn't exist goes last. A tab shows settings when
  # some are placed on it (`admin_tab`), it lists them, or it is an Advanced
  # tab (`advanced`); a feature is for moderators when one of its tabs is.
  def self.placed(core, declarations, tab_settings)
    with_settings = ->(item_id, tab) do
      levels = tab["settings"] || tab_settings["#{item_id}/#{tab["id"]}"] || {}
      levels = { "common" => levels } if levels.is_a?(Array)
      settings = tab["advanced"] || levels.values.any?(&:present?)
      settings ? tab.merge("hasSettings" => true) : tab
    end
    extra_tabs = declarations["tabs"].group_by { _1["item"] }
    resolved = ->(feature) do
      item = feature["item"]
      extra = extra_tabs[item["id"]] || []
      tabs =
        place_after(feature["tabs"] || [], extra.map { [_1["after"], _1["before"], _1["tab"]] }) do
          _1["id"]
        end
      added = item["plugin"] ? tabs : extra.map { _1["tab"] }
      item = item.merge("moderator" => true) if added.any? { _1["moderator"] }
      feature.merge("item" => item, "tabs" => tabs.map { with_settings.(item["id"], _1) })
    end

    section_ids = core["sections"].map { _1["id"] }
    plugin_features = declarations["features"].map { _1.reverse_merge("tabs" => []) }
    features =
      core["sections"].flat_map do |section|
        own = core["features"].select { _1["section"] == section["id"] }
        added =
          plugin_features
            .select { _1["section"] == section["id"] }
            .map { [_1["after"], _1["before"], _1.except("after", "before")] }
        place_after(own, added) { _1["item"]["id"] }
      end
    unplaced = plugin_features.reject { section_ids.include?(_1["section"]) }

    core.merge("features" => (features + unplaced).map(&resolved))
  end

  # The plugins without features of their own belong to the section of the
  # feature their settings sit on (`settings_tab`): the sidebar highlights
  # that section on their pages and keeps them out of "Other".
  def self.with_settings_plugins(data, plugins)
    section_of = data["features"].to_h { [_1["item"]["id"], _1["section"]] }
    by_section =
      plugins
        .select { _1.admin_features[:settings_tab].present? && _1.admin_features[:features].blank? }
        .group_by { section_of[_1.admin_features[:settings_tab].split("/").first] }
    sections =
      data["sections"].map do |section|
        section.merge("plugins" => (by_section[section["id"]] || []).map(&:name).sort)
      end
    data.merge("sections" => sections)
  end

  # Places `[after, before, entry]`s into `list` after the entry with id
  # `after` (or before the one with id `before`), following chains (b after
  # a, a after core) whatever order they come in; the rest go at the end.
  def self.place_after(list, entries, &id)
    list = list.dup
    pending = entries
    while pending.any?
      ready =
        pending.select do |after, before, _|
          anchor = after || before
          anchor.nil? || list.any? { id.(_1) == anchor }
        end
      break if ready.empty?
      ready.each do |after, before, entry|
        if before
          list.insert(list.index { id.(_1) == before }, entry)
        else
          index = after && list.index { id.(_1) == after }
          index ? list.insert(index + 1, entry) : list.push(entry)
        end
      end
      pending -= ready
    end
    list + pending.map(&:last)
  end

  def self.for_moderators(data)
    overviews = data["adminFeatures"]["moderatorOverviews"]
    moderator_tab = ->(item_id, tab) do
      tab["overview"] ? overviews.include?(item_id) : tab["moderator"]
    end
    features =
      data["adminIa"]["features"].filter_map do |feature|
        item = feature["item"]
        tabs = feature["tabs"].select { moderator_tab.(item["id"], _1) }
        feature.merge("tabs" => tabs) if item["moderator"] && tabs.any?
      end

    data.merge("adminIa" => data["adminIa"].merge("features" => features))
  end

  def self.declared(plugin, kind, key)
    (plugin.admin_features[kind] || []).map do |entry|
      entry.merge(key => { plugin: plugin.name }.merge(entry[key]))
    end
  end
  private_class_method :full_json,
                       :placed,
                       :place_after,
                       :for_moderators,
                       :declared,
                       :with_settings_plugins
end
