# frozen_string_literal: true

# Spike: what the new admin navigation needs from the server, resolved:
# core's map (config/admin_features.yml, see AdminFeatures) with the features
# and tabs plugins declare in theirs placed in it (each naming its plugin),
# the redirects of old URLs (core's in `adminIa`, plugins' as declared, see
# AdminRedirects), the features whose Overview moderators see, and each tab's
# settings by level. An admin page's first load carries it
# (AdminNavigationPreload); otherwise staff load it on their first admin page
# (GET /admin/features/registry.json).
#
# Resolved per user: moderators get only the features and tabs they can use
# (`moderator`, or an Overview whose summary they see). Everything it reads is
# fixed once the app boots (YAML, plugins, setting definitions), so outside
# development and test it is built once per process, locale and list of plugins:
# they're listed by their names in the request's locale, as today's Plugins
# page, and sites sharing a process can have different ones
# (Plugin::Instance#visible?).
module AdminFeatureData
  def self.as_json(guardian = nil)
    plugins = Discourse.plugins_sorted_by_name(enabled_only: false)
    data =
      if Rails.env.local?
        build(plugins)
      else
        (@full_json ||= {})[[I18n.locale, plugins.map(&:name)]] ||= frozen(build(plugins))
      end
    guardian.nil? || guardian.is_admin? ? data : for_moderators(data)
  end

  # Frozen through and through, as a copy: what it shares with the YAML and
  # plugins stays as it is.
  def self.frozen(value)
    case value
    when Hash
      value.to_h { |key, item| [key, frozen(item)] }.freeze
    when Array
      value.map { frozen(_1) }.freeze
    else
      value.dup.freeze
    end
  end

  def self.build(plugins)
    tab_settings = SiteSetting.admin_tab_settings
    declarations =
      {
        sections: plugins.flat_map { plugin_sections(_1) },
        features: plugins.flat_map { declared(_1, :features, :item) },
        tabs: plugins.flat_map { declared(_1, :tabs, :tab) },
        settings_plugins: plugins.filter_map { settings_plugin(_1) },
      }.deep_transform_keys { _1.to_s.camelize(:lower) }

    {
      "adminIa" => placed(AdminFeatures.core_json, declarations, tab_settings),
      "adminFeatures" => {
        "redirects" => AdminRedirects.plugin_entries(plugins),
        "moderatorOverviews" => AdminFeatureSummaries.moderator_features,
        "pluginSwitches" => plugins.to_h { [_1.name, _1.enabled_site_setting] }.compact,
      },
      "adminTabSettings" => tab_settings,
    }
  end

  # Core's features with plugins' features placed in their sections and
  # plugins' tabs in their features (`after`/`before` an id, else last; a
  # section's `order` puts the features it lists first, in that order). A
  # tab shows settings when some are placed on it (`admin_tab`), it lists
  # them, or it is an Advanced tab; a feature is for moderators when one of
  # its tabs is.
  def self.placed(core, declarations, tab_settings)
    core = core.merge("sections" => core["sections"] + declarations["sections"])
    plugin_tab = ->(item_id, tab) do
      levels = tab["settings"] || tab_settings["#{item_id}/#{tab["id"]}"] || {}
      levels = { "common" => levels } if levels.is_a?(Array)
      tab.merge("hasSettings" => !!tab["advanced"] || levels.values.any?(&:present?))
    end
    core_features =
      core["features"].map do |feature|
        tabs = feature["tabs"]&.map { plugin_tab.(feature["item"]["id"], _1) }
        tabs ? feature.merge("tabs" => tabs) : feature
      end
    extra_tabs = declarations["tabs"].group_by { _1["item"] }
    with_plugin_tabs = ->(feature) do
      item = feature["item"]
      extra = extra_tabs[item["id"]] || []
      next feature if extra.empty?
      tabs =
        place_after(
          feature["tabs"] || [],
          extra.map { [_1["after"], _1["before"], plugin_tab.(item["id"], _1["tab"])] },
        ) { _1["id"] }
      moderator = item["moderator"] || extra.any? { _1["tab"]["moderator"] }
      feature.merge("item" => item.merge(moderator ? { "moderator" => true } : {}), "tabs" => tabs)
    end
    plugin_features =
      declarations["features"].map do |feature|
        tabs = (feature["tabs"] || []).map { plugin_tab.(feature["item"]["id"], _1) }
        moderator = feature["item"]["moderator"] || tabs.any? { _1["moderator"] }
        item = feature["item"].merge(moderator ? { "moderator" => true } : {})
        feature.merge("item" => item, "tabs" => tabs)
      end

    features =
      core["sections"].flat_map do |section|
        own = core_features.select { _1["section"] == section["id"] }
        added =
          plugin_features
            .select { _1["section"] == section["id"] }
            .map { [_1["after"], _1["before"], _1.except("after", "before")] }
        order = section["order"] || []
        listed, added = added.partition { |*, feature| order.include?(feature["item"]["id"]) }
        own =
          (own + listed.map(&:last)).sort_by.with_index do |feature, index|
            [order.index(feature["item"]["id"]) || order.size, index]
          end
        place_after(own, added) { _1["item"]["id"] }.map(&with_plugin_tabs)
      end
    with_settings_plugins(core.merge("features" => features), declarations["settingsPlugins"])
  end

  # A plugin without features of its own belongs to the section of the
  # feature its settings sit on (`settings_tab`): the sidebar highlights that
  # section on the plugin's pages. One without tabs either belongs to that
  # tab, its settings page a page under it (Footnote in Composer › Formatting).
  # One whose settings are all Legacy belongs nowhere: they show on All
  # settings only (Narrative bot).
  def self.with_settings_plugins(data, settings_plugins)
    section_of = data["features"].to_h { [_1["item"]["id"], _1["section"]] }
    names = ->(list) { list&.map { _1["name"] } }
    by_section = settings_plugins.group_by { section_of[_1["settingsTab"].split("/").first] }
    by_tab = settings_plugins.reject { _1["hasTabs"] }.group_by { _1["settingsTab"] }
    sections =
      data["sections"].map do |section|
        plugins = names.(by_section[section["id"]])
        plugins ? section.merge("plugins" => plugins) : section
      end
    features =
      data["features"].map do |feature|
        tabs =
          feature["tabs"]&.map do |tab|
            plugins = names.(by_tab["#{feature["item"]["id"]}/#{tab["id"]}"])
            plugins ? tab.merge("plugins" => plugins) : tab
          end
        tabs ? feature.merge("tabs" => tabs) : feature
      end
    data.merge("sections" => sections, "features" => features)
  end

  def self.settings_plugin(plugin)
    declared = plugin.admin_features
    return if declared[:settings_tab].blank? || declared[:features].present?
    return if only_legacy_settings?(plugin)
    { name: plugin.name, settings_tab: declared[:settings_tab], has_tabs: declared[:tabs].present? }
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
        tabs = (feature["tabs"] || []).select { moderator_tab.(item["id"], _1) }
        feature.merge("tabs" => tabs) if item["moderator"] || tabs.any?
      end

    without_admin_only = ->(redirects) { redirects.reject { _1["admin_only"] } }
    data.merge(
      "adminIa" =>
        data["adminIa"].merge(
          "pages" => data["adminIa"]["pages"].select { _1["moderator"] },
          "features" => features,
          "redirects" => without_admin_only.(data["adminIa"]["redirects"]),
        ),
      "adminFeatures" =>
        data["adminFeatures"].merge(
          "redirects" => without_admin_only.(data["adminFeatures"]["redirects"]),
        ),
    )
  end

  def self.only_legacy_settings?(plugin)
    levels =
      SiteSetting.plugins.filter_map do |name, owner|
        SiteSetting.admin_placements.dig(name, :level) if owner == plugin.name
      end
    levels.present? && levels.all?("legacy")
  end

  # Sections a plugin adds for its own features, after core's: a core group
  # (`groups:`) can show them as parts of its page; one naming a section no
  # plugin declares hides itself.
  def self.plugin_sections(plugin)
    (plugin.admin_features[:sections] || []).map { { plugin: plugin.name }.merge(_1) }
  end

  def self.declared(plugin, kind, key)
    (plugin.admin_features[kind] || []).map do |entry|
      entry.merge(key => { plugin: plugin.name }.merge(entry[key]))
    end
  end
  private_class_method :build,
                       :frozen,
                       :for_moderators,
                       :declared,
                       :plugin_sections,
                       :with_settings_plugins,
                       :settings_plugin,
                       :only_legacy_settings?
end
