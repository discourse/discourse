# frozen_string_literal: true

# Spike: the admin navigation lists only what plugins place (features and tabs
# in config/admin_features.yml, or settings with an `admin_tab`). A plugin
# that places nothing is reached only through its Settings button on the
# Plugins list, which is for third-party plugins only.
RSpec.describe "Bundled plugins' admin features" do
  # Each bundled plugin: its directory, name, plugin.rb and what its
  # config/admin_features.yml declares (read as AdminFeatures reads it).
  def plugins
    Dir[Rails.root.join("plugins/*/plugin.rb")].map do |path|
      dir = File.dirname(path)
      features = File.join(dir, "config/admin_features.yml")
      source = File.read(path)
      {
        dir:,
        name: source[/^# name: (\S+)/, 1],
        source:,
        declares: File.exist?(features),
        declared: AdminFeatures.load(features),
      }
    end
  end

  # `[name, options]` for each setting in a settings file. A plugin's visible
  # settings sit on its `settings_tab` at `common` unless they say otherwise,
  # as SiteSetting.load_settings places them.
  def settings_in(file)
    return [] if !File.exist?(file)
    plugin = file.to_s.start_with?(Rails.root.join("plugins").to_s)
    tab =
      plugin &&
        AdminFeatures.load(File.join(File.dirname(file), "admin_features.yml"))[:settings_tab]

    YAML
      .safe_load_file(file, aliases: true)
      .values
      .flat_map(&:to_a)
      .map do |name, opts|
        opts = { "default" => opts } if plugin && !opts.is_a?(Hash)
        next name, opts if !plugin || opts["hidden"] || !(opts["admin_tab"] || tab)
        [name, { "admin_tab" => tab, "admin_level" => "common" }.merge(opts)]
      end
  end

  def plugin_settings
    Dir[Rails.root.join("plugins/*/config/settings.yml")].flat_map { settings_in(_1) }
  end

  def visible_settings(dir)
    settings_in(File.join(dir, "config/settings.yml")).filter_map do |_, opts|
      opts = { "default" => opts } if !opts.is_a?(Hash)
      opts if !opts["hidden"]
    end
  end

  # `[item id, tab]` for each tab a plugin declares, on its features or others'.
  def declared_tabs(declared)
    [
      *declared[:features]&.flat_map do |feature|
        feature[:tabs].map { [feature.dig(:item, :id), _1] }
      end,
      *declared[:tabs]&.map { [_1[:item], _1[:tab]] },
    ]
  end

  # `[key, tab, feature]` for each tab of a plugin's own features.
  def feature_tabs
    plugins.flat_map do |plugin|
      (plugin[:declared][:features] || []).flat_map do |feature|
        feature[:tabs].map { ["#{feature.dig(:item, :id)}/#{_1[:id]}", _1, feature] }
      end
    end
  end

  # Deliberately left out of the navigation; reached from Advanced › Plugins
  # (PM 420271 post 213).
  def unplaced_by_design = %w[automation]

  it "places every bundled plugin with an admin page or settings" do
    unplaced =
      plugins.filter_map do |plugin|
        name, declared = plugin.values_at(:name, :declared)
        next if unplaced_by_design.include?(name)
        admin_page = plugin[:source].include?("add_admin_route")
        settings = visible_settings(plugin[:dir])
        next if !admin_page && settings.empty?

        placed = [
          *declared[:features]&.map { _1.dig(:item, :plugin) },
          *declared[:tabs]&.map { _1.dig(:tab, :plugin) },
        ].include?(name)
        # A plugin without an admin page is placed by its settings: each on a
        # tab, or explicitly left to All settings as legacy.
        placed ||=
          !admin_page &&
            settings.all? { |opts| opts["admin_tab"] || opts["admin_level"] == "legacy" }

        name if !placed
      end

    expect(unplaced).to eq([])
  end

  # One place to turn a feature on and off: the switch in its header. AI spans
  # many features, so its Overview says how to turn it on, and Cake day is one
  # part of Anniversaries, so it's a checkbox on its tab.
  it "gives a plugin's feature the switch of the plugin's setting" do
    without_switch =
      plugins.filter_map do |plugin|
        name, declared = plugin.values_at(:name, :declared)
        next if %w[discourse-ai discourse-cakeday].include?(name)
        own = (declared[:features] || []).select { _1.dig(:item, :plugin) == name }
        enabling = plugin[:source][/^enabled_site_setting :(\w+)/, 1]
        setting = settings_in(File.join(plugin[:dir], "config/settings.yml")).to_h[enabling]
        next if own.empty? || !setting || setting["hidden"]

        switches = own.map { _1.dig(:item, :toggle_setting) }
        name if !switches.include?(enabling)
      end

    expect(without_switch).to eq([])
  end

  # Its setting is hidden from settings lists, so without this the plugin's
  # page doesn't say that it is off. A conceptual change can't be switched in
  # the admin.
  it "shows the upcoming change that turns a plugin on" do
    without_switch =
      plugins.filter_map do |plugin|
        name, declared = plugin.values_at(:name, :declared)
        enabling = plugin[:source][/^enabled_site_setting :(\w+)/, 1]
        setting = settings_in(File.join(plugin[:dir], "config/settings.yml")).to_h[enabling]
        status = setting["upcoming_change"]&.dig("status") if setting
        next if !plugin[:declares] || status.nil? || status == "conceptual"

        shown = [
          *declared[:features]&.map { _1.dig(:item, :upcoming_change) },
          *declared_tabs(declared).map { _2[:upcoming_change] },
        ]
        name if shown.exclude?(enabling)
      end

    expect(without_switch).to eq([])
  end

  # Tabs show their settings in place (`admin_tab` in settings.yml) or open an
  # admin page by its route, so the feature's breadcrumbs and sidebar follow.
  it "has no tab that links to an admin page by URL" do
    linking =
      plugins.flat_map do |plugin|
        declared_tabs(plugin[:declared]).filter_map do |item, tab|
          "#{item}/#{tab[:id]}" if tab[:href]&.start_with?("/admin")
        end
      end

    expect(linking).to eq([])
  end

  # A plugin's settings page lists only its visible settings, so for a plugin
  # whose settings are all hidden (an upcoming change's switch) it says
  # "Settings could not be found". No tab may open it, and today's link to it
  # goes to the feature instead.
  it "sends nothing to the settings page of a plugin without visible settings" do
    declaring =
      plugins
        .select { _1[:declares] }
        .map do |plugin|
          visible =
            settings_in(File.join(plugin[:dir], "config/settings.yml")).any? do |_, opts|
              !(opts.is_a?(Hash) && opts["hidden"])
            end
          plugin.merge(visible:)
        end
    empty = declaring.reject { _1[:visible] }.map { _1[:name] }

    opens_empty_page = ->(tab) do
      href_plugin = tab[:href]&.[](%r{\A/admin/plugins/([^/?]+)(?:/settings)?\z}, 1)
      route_plugin = tab[:route_models]&.first if %w[
        adminPlugins.show
        adminPlugins.show.settings
      ].include?(tab[:route])
      empty.include?(href_plugin || route_plugin)
    end

    problems =
      declaring.flat_map do |plugin|
        declared = plugin[:declared]
        opening =
          declared_tabs(declared).filter_map do |item, tab|
            "#{item}/#{tab[:id]}" if opens_empty_page.(tab)
          end
        settings_url = "/admin/plugins/#{plugin[:name]}/settings"
        unredirected =
          if empty.include?(plugin[:name]) &&
               (declared[:redirects] || []).none? { _1[:from] == settings_url }
            [settings_url]
          end
        [*opening, *unredirected]
      end

    expect(problems).to eq([])
  end

  # Settings at `admin_level: form` are shown by their tab's form; on a tab
  # with its own page, that page is the form, so the tab opens it
  # (`settings_page`) instead of a lone button to it.
  it "opens the page of a tab whose page edits its settings" do
    form_tabs =
      plugin_settings
        .filter_map do |_, opts|
          opts["admin_tab"] if opts.is_a?(Hash) && opts["admin_level"] == "form"
        end
        .to_set

    stubs =
      feature_tabs.filter_map do |key, tab|
        key if tab[:route] && !tab[:settings_page] && form_tabs.include?(key)
      end

    expect(stubs).to eq([])
  end

  # The feature's switch is in its header, so a tab with its own page whose
  # only setting is that switch would show nothing but a button to the page.
  it "opens the page of a tab whose only setting is the feature's switch" do
    shown =
      plugin_settings.each_with_object(Hash.new { |h, k| h[k] = [] }) do |(name, opts), tabs|
        next if !opts.is_a?(Hash) || !%w[common form].include?(opts["admin_level"])
        tabs[opts["admin_tab"]] << name
      end

    lone_buttons =
      feature_tabs.filter_map do |key, tab, feature|
        switch = feature.dig(:item, :toggle_setting)
        key if tab[:route] && !tab[:settings_page] && shown[key] == [switch]
      end

    expect(lone_buttons).to eq([])
  end

  # A switch its own validation can refuse says "Needs setup" instead, so the
  # feature has to have a Set up card.
  it "declares what a switch can't be turned on without" do
    # Off by default in a mode that needs nothing.
    exceptions = %w[enable_discourse_id ai_discord_search_enabled]
    validated =
      [
        Rails.root.join("config/site_settings.yml"),
        *Dir[Rails.root.join("plugins/*/config/settings.yml")],
      ].flat_map { settings_in(_1) }
        .filter_map { |name, opts| name if opts.is_a?(Hash) && opts["validator"] }
    items =
      [AdminFeatures.core, *plugins.map { _1[:declared] }].flat_map do |declared|
        (declared[:features] || []).map { _1[:item] }
      end
    undeclared =
      items.filter_map do |item|
        switch = item[:toggle_setting]
        next if validated.exclude?(switch) || exceptions.include?(switch)
        switch if !item[:setup_settings] && !item[:setup_feature]
      end
    required =
      Discourse
        .authenticators
        .reject { exceptions.include?(_1.enable_setting.to_s) }
        .to_h { [_1.enable_setting.to_s, _1.required_settings.map(&:to_s).sort] }
    differing =
      items.filter_map do |item|
        switch = item[:toggle_setting]
        next if required[switch].blank? || validated.exclude?(switch)
        switch if item[:setup_settings]&.sort != required[switch]
      end

    expect(undeclared).to eq([])
    expect(differing).to eq([])
  end

  # A setting without `admin_tab` shows only in All settings' "No other home".
  # A tab's `groups:` make it a simple form (admin-ia-forms.gjs). A group with
  # its own component may also edit hidden settings (About's cards).
  it "groups a simple form from its tab's settings, each once, under named cards" do
    # Read from the files, so core's CI (no plugins loaded) checks plugins too.
    tabs =
      [
        Rails.root.join("config/site_settings.yml"),
        *Dir[Rails.root.join("plugins/*/config/settings.yml")],
      ].flat_map { settings_in(_1) }
        .filter_map do |name, opts|
          [opts["admin_tab"], name] if opts.is_a?(Hash) && opts["admin_tab"] && !opts["hidden"]
        end
        .group_by(&:first)
        .transform_values { _1.map(&:last) }
    # …and what's placed in code (default_locale).
    SiteSetting.admin_placements.each { |name, at| (tabs[at[:tab]] ||= []) << name.to_s }
    headings =
      [
        Rails.root.join("config/locales/client.en.yml"),
        *Dir[Rails.root.join("plugins/*/config/locales/client.en.yml")],
      ].flat_map do |file|
        YAML
          .safe_load_file(file)
          .dig("en", "admin_js", "admin", "new_navigation", "settings_form", "groups")
          &.keys || []
      end
    seen = Hash.new { |h, k| h[k] = [] }
    problems =
      [AdminFeatures.core, *plugins.map { _1[:declared] }].flat_map do |declared|
        declared_tabs(declared).flat_map do |item, tab|
          key = "#{item}/#{tab[:id]}"
          on_tab = tabs[key] || []
          (tab[:groups] || []).flat_map do |group|
            group[:settings].each { seen[_1] << key }
            [
              *(group[:component] ? [] : group[:settings] - on_tab).map do
                "#{key}: #{_1} isn't on the tab"
              end,
              *("#{key}: no heading for #{group[:id]}" if headings.exclude?(group[:id].to_s)),
            ]
          end
        end
      end
    twice = seen.select { _2.size > 1 }.map { |name, keys| "#{name}: #{keys.join(", ")}" }

    expect(problems + twice).to eq([])
  end

  # An `inline` dependent shows only under the setting it depends on, so it has
  # to be on that setting's tab, at its level.
  it "keeps inline dependent settings with the setting they show under" do
    settings =
      [
        Rails.root.join("config/site_settings.yml"),
        *Dir[Rails.root.join("plugins/*/config/settings.yml")],
      ].flat_map { settings_in(_1) }.to_h.select { |_, opts| opts.is_a?(Hash) }
    place = ->(opts) { [opts["admin_tab"], opts["admin_level"] || "advanced"] }

    apart =
      settings.filter_map do |name, opts|
        next if opts["dependent_setting_display"] != "inline"
        parents = settings.values_at(*opts["depends_on"])
        name if parents.none? { place.(_1) == place.(opts) }
      end

    expect(apart).to eq([])
  end

  it "gives every visible setting in a settings file a tab" do
    homeless =
      [
        Rails.root.join("config/site_settings.yml"),
        *Dir[Rails.root.join("plugins/*/config/settings.yml")].reject do |file|
          unplaced_by_design.include?(File.basename(File.dirname(File.dirname(file))))
        end,
      ].flat_map do |file|
        settings_in(file).filter_map do |name, opts|
          opts = { "default" => opts } if !opts.is_a?(Hash)
          name if !opts["hidden"] && !opts["admin_tab"]
        end
      end

    expect(homeless).to eq([])
  end
end
