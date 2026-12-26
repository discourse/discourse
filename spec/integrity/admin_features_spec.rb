# frozen_string_literal: true

# A bundled plugin's admin page that no feature or tab places lands in the
# admin sidebar's "Other", which is for third-party plugins only.
RSpec.describe "Bundled plugins' admin features" do
  it "places every bundled plugin's admin page in a feature" do
    unplaced =
      Dir[Rails.root.join("plugins/*/plugin.rb")].filter_map do |path|
        source = File.read(path)
        next if source.exclude?("add_admin_route")

        name = source[/^# name: (\S+)/, 1]
        file = File.join(File.dirname(path), "config/admin_features.yml")
        declared = File.exist?(file) ? YAML.safe_load_file(file, symbolize_names: true) : {}
        placed = [
          *declared[:features]&.map { _1.dig(:item, :plugin) },
          *declared[:tabs]&.map { _1.dig(:tab, :plugin) },
        ]
        name if placed.exclude?(name)
      end

    expect(unplaced).to eq([])
  end

  # One place to turn a feature on and off: the switch in its header. A plugin
  # behind an upcoming change (a hidden setting) is turned on there instead,
  # and AI spans many features, so its own page has its switch.
  it "gives a plugin's feature the switch of the plugin's setting" do
    without_switch =
      Dir[Rails.root.join("plugins/*/config/admin_features.yml")].filter_map do |file|
        dir = File.dirname(file, 2)
        source = File.read(File.join(dir, "plugin.rb"))
        name = source[/^# name: (\S+)/, 1]
        next if name == "discourse-ai"

        own = (AdminFeatures.load(file)[:features] || []).select { _1.dig(:item, :plugin) == name }
        enabling = source[/^enabled_site_setting :(\w+)/, 1]
        settings = File.join(dir, "config/settings.yml")
        next if own.empty? || enabling.nil? || !File.exist?(settings)

        setting =
          YAML.safe_load_file(settings, aliases: true).values.compact.reduce(:merge)[enabling]
        next if setting.is_a?(Hash) && setting["hidden"]

        switches =
          own.flat_map { |feature| [feature[:item], *feature[:tabs]].pluck(:toggle_setting) }
        name if switches.exclude?(enabling)
      end

    expect(without_switch).to eq([])
  end

  # Its setting is hidden from settings lists, so without this the plugin's
  # page doesn't say that it is off. An Overview says it with a setup step. A
  # conceptual change can't be switched in the admin.
  it "shows the upcoming change that turns a plugin on" do
    without_switch =
      Dir[Rails.root.join("plugins/*/config/admin_features.yml")].filter_map do |file|
        dir = File.dirname(file, 2)
        enabling = File.read(File.join(dir, "plugin.rb"))[/^enabled_site_setting :(\w+)/, 1]
        settings = File.join(dir, "config/settings.yml")
        next if enabling.nil? || !File.exist?(settings)

        setting =
          YAML.safe_load_file(settings, aliases: true).values.compact.reduce(:merge)[enabling]
        status = setting["upcoming_change"]&.dig("status") if setting.is_a?(Hash)
        next if status.nil? || status == "conceptual"

        declared = AdminFeatures.load(file)
        tabs =
          (declared[:features] || []).flat_map { _1[:tabs] } + (declared[:tabs] || []).pluck(:tab)
        shown = tabs.any? { _1[:overview] || _1[:upcoming_change] == enabling }
        File.basename(dir) if !shown
      end

    expect(without_switch).to eq([])
  end

  it "names an existing plugin on each plugin's features" do
    unknown =
      Dir[Rails.root.join("plugins/*/config/admin_features.yml")].flat_map do |file|
        name = File.read(File.join(File.dirname(file, 2), "plugin.rb"))[/^# name: (\S+)/, 1]
        (AdminFeatures.load(file)[:features] || []).filter_map do |feature|
          plugin = feature.dig(:item, :plugin)
          "#{name}: #{plugin}" if plugin != name
        end
      end

    expect(unknown).to eq([])
  end

  # Tabs show their settings in place (`admin_tab` in settings.yml) or open an
  # admin page by its route, so the feature's breadcrumbs and sidebar follow.
  it "has no tab that links to an admin page by URL" do
    linking =
      Dir[Rails.root.join("plugins/*/config/admin_features.yml")].flat_map do |file|
        declared = YAML.safe_load_file(file, symbolize_names: true)
        tabs = [
          *declared[:features]&.flat_map do |feature|
            feature[:tabs].map { [feature.dig(:item, :id), _1] }
          end,
          *declared[:tabs]&.map { [_1[:item], _1[:tab]] },
        ]
        tabs.filter_map { |item, tab| "#{item}/#{tab[:id]}" if tab[:href]&.start_with?("/admin") }
      end

    expect(linking).to eq([])
  end

  # A plugin's settings page lists only its visible settings, so for a plugin
  # whose settings are all hidden (an upcoming change's switch) it says
  # "Settings could not be found". No tab may open it, and today's link to it
  # goes to the feature instead.
  it "sends nothing to the settings page of a plugin without visible settings" do
    plugins =
      Dir[Rails.root.join("plugins/*/config/admin_features.yml")].map do |file|
        dir = File.dirname(file, 2)
        settings = File.join(dir, "config/settings.yml")
        visible =
          File.exist?(settings) &&
            YAML
              .safe_load_file(settings, aliases: true)
              .values
              .flat_map { _1.to_a }
              .any? { |_, opts| !(opts.is_a?(Hash) && opts["hidden"]) }
        {
          name: File.read(File.join(dir, "plugin.rb"))[/^# name: (\S+)/, 1],
          visible:,
          declared: YAML.safe_load_file(file, symbolize_names: true),
        }
      end
    empty = plugins.reject { _1[:visible] }.map { _1[:name] }

    opens_empty_page = ->(tab) do
      href_plugin = tab[:href]&.[](%r{\A/admin/plugins/([^/?]+)(?:/settings)?\z}, 1)
      route_plugin = tab[:route_models]&.first if %w[
        adminPlugins.show
        adminPlugins.show.settings
      ].include?(tab[:route])
      empty.include?(href_plugin || route_plugin)
    end

    problems =
      plugins.flat_map do |plugin|
        declared = plugin[:declared]
        tabs = [
          *declared[:features]&.flat_map do |feature|
            feature[:tabs].map { [feature.dig(:item, :id), _1] }
          end,
          *declared[:tabs]&.map { [_1[:item], _1[:tab]] },
        ]
        opening = tabs.filter_map { |item, tab| "#{item}/#{tab[:id]}" if opens_empty_page.(tab) }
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
      Dir[Rails.root.join("plugins/*/config/settings.yml")]
        .flat_map { YAML.safe_load_file(_1, aliases: true).values.flat_map(&:to_a) }
        .filter_map do |_, opts|
          opts["admin_tab"] if opts.is_a?(Hash) && opts["admin_level"] == "form"
        end
        .to_set

    stubs =
      Dir[Rails.root.join("plugins/*/config/admin_features.yml")].flat_map do |file|
        declared = YAML.safe_load_file(file, symbolize_names: true)
        own_tabs =
          (declared[:features] || []).flat_map do |feature|
            feature[:tabs].map { [feature.dig(:item, :id), _1] }
          end
        added_tabs = (declared[:tabs] || []).map { [_1[:item], _1[:tab]] }
        (own_tabs + added_tabs).filter_map do |item_id, tab|
          key = "#{item_id}/#{tab[:id]}"
          key if tab[:route] && !tab[:settings_page] && form_tabs.include?(key)
        end
      end

    expect(stubs).to eq([])
  end

  # A tab's `groups:` put its simple form's settings in named cards
  # (admin-ia-forms.gjs). Read from the files, so core's CI (no plugins
  # loaded) checks plugins too.
  it "groups a simple form from its tab's settings, each once, under named cards" do
    tabs = Hash.new { |h, k| h[k] = [] }
    settings_files.each do |file, settings_tab|
      YAML
        .safe_load_file(file, aliases: true)
        .values
        .flat_map { _1.is_a?(Hash) ? _1.to_a : [] }
        .each do |name, opts|
          opts = {} if !opts.is_a?(Hash)
          tab = opts["admin_tab"] || settings_tab
          tabs[tab] << name if tab && !opts["hidden"]
        end
    end
    # …and what's placed in code.
    SiteSetting.admin_placements.each { |name, at| tabs[at[:tab]] << name.to_s }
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
      [
        AdminFeatures.core,
        *Dir[Rails.root.join("plugins/*/config/admin_features.yml")].map { AdminFeatures.load(_1) },
      ].flat_map do |declared|
        declared_tabs(declared).flat_map do |item, tab|
          key = "#{item}/#{tab[:id]}"
          (tab[:groups] || []).flat_map do |group|
            group[:settings].each { seen[_1] << key }
            # A card's own component (`component:`) also edits the hidden
            # settings config areas may load.
            editable_hidden = group[:component] ? config_area_hidden_settings : []
            [
              *(group[:settings] - tabs[key] - editable_hidden).map do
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
    dependents = {}
    places = {}
    settings_files.each do |file, settings_tab|
      YAML
        .safe_load_file(file, aliases: true)
        .values
        .flat_map { _1.is_a?(Hash) ? _1.to_a : [] }
        .each do |name, opts|
          opts = {} if !opts.is_a?(Hash)
          level = opts["admin_level"] || (settings_tab ? "common" : "advanced")
          places[name] = [opts["admin_tab"] || settings_tab, level]
          dependents[name] = opts["depends_on"] if opts["dependent_setting_display"] == "inline"
        end
    end

    apart =
      dependents.filter_map do |name, parents|
        name if places.values_at(*parents).exclude?(places[name])
      end

    expect(apart).to eq([])
  end

  # Without a tab, a setting is only in All settings, under "No other home".
  # Automation is all UI: its switch is on its page.
  it "gives every visible setting a tab" do
    homeless =
      settings_files.flat_map do |file, settings_tab|
        next [] if settings_tab || file.to_s.include?("/plugins/automation/")
        YAML
          .safe_load_file(file, aliases: true)
          .values
          .flat_map { _1.is_a?(Hash) ? _1.to_a : [] }
          .filter_map do |name, opts|
            opts = {} if !opts.is_a?(Hash)
            name if !opts["hidden"] && !opts["admin_tab"]
          end
      end

    expect(homeless).to eq([])
  end

  def config_area_hidden_settings
    Admin::Config::SiteSettingsController::ADMIN_CONFIG_AREA_ALLOWLISTED_HIDDEN_SETTINGS.map(&:to_s)
  end

  # `[file, settings_tab]` for core's and each bundled plugin's settings file;
  # a plugin's settings without an admin_tab sit on its `settings_tab`.
  def settings_files
    [
      [Rails.root.join("config/site_settings.yml"), nil],
      *Dir[Rails.root.join("plugins/*/config/settings.yml")].map do |file|
        [
          file,
          AdminFeatures.load(File.join(File.dirname(file), "admin_features.yml"))[:settings_tab],
        ]
      end,
    ]
  end

  # `[item id, tab]` for each tab a file declares, on its features or others'.
  def declared_tabs(declared)
    [
      *declared[:features]&.flat_map do |feature|
        feature[:tabs].map { [feature.dig(:item, :id), _1] }
      end,
      *declared[:tabs]&.map { [_1[:item], _1[:tab]] },
    ]
  end
end
