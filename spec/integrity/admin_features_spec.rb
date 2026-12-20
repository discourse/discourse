# frozen_string_literal: true

# Spike: the admin navigation lists only what plugins place (features and tabs
# in config/admin_features.yml, or settings with an `admin_tab`). A plugin
# that places nothing is reached only through its Settings button on the
# Plugins list, which is for third-party plugins only.
RSpec.describe "Bundled plugins' admin features" do
  def visible_settings(dir)
    file = File.join(dir, "config/settings.yml")
    return [] if !File.exist?(file)

    YAML
      .safe_load_file(file, aliases: true)
      .values
      .flat_map { _1.to_a }
      .filter_map do |_, opts|
        opts = { "default" => opts } if !opts.is_a?(Hash)
        opts if !opts["hidden"]
      end
  end

  it "places every bundled plugin with an admin page or settings" do
    # Placed by AN1 (a)/(b): an Anniversaries tile, and settings made legacy.
    pending_placement = %w[discourse-cakeday discourse-narrative-bot]

    unplaced =
      Dir[Rails.root.join("plugins/*/plugin.rb")].filter_map do |path|
        dir = File.dirname(path)
        source = File.read(path)
        name = source[/^# name: (\S+)/, 1]
        admin_page = source.include?("add_admin_route")
        settings = visible_settings(dir)
        next if !admin_page && settings.empty?

        file = File.join(dir, "config/admin_features.yml")
        declared = File.exist?(file) ? YAML.safe_load_file(file, symbolize_names: true) : {}
        placed = [
          *declared[:features]&.map { _1.dig(:item, :plugin) },
          *declared[:tabs]&.map { _1.dig(:tab, :plugin) },
        ].include?(name)
        # A plugin without an admin page is placed by its settings: each on a
        # tab, or explicitly left to All settings as legacy.
        placed ||=
          !admin_page &&
            settings.all? { |opts| opts["admin_tab"] || opts["admin_level"] == "legacy" }

        name if !placed && pending_placement.exclude?(name)
      end

    expect(unplaced).to eq([])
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
        (declared[:features] || []).flat_map do |feature|
          feature[:tabs].filter_map do |tab|
            key = "#{feature.dig(:item, :id)}/#{tab[:id]}"
            key if tab[:route] && !tab[:settings_page] && form_tabs.include?(key)
          end
        end
      end

    expect(stubs).to eq([])
  end

  # The feature's switch is in its header, so a tab with its own page whose
  # only setting is that switch would show nothing but a button to the page.
  it "opens the page of a tab whose only setting is the feature's switch" do
    shown =
      Dir[Rails.root.join("plugins/*/config/settings.yml")]
        .flat_map { YAML.safe_load_file(_1, aliases: true).values.flat_map(&:to_a) }
        .each_with_object(Hash.new { |h, k| h[k] = [] }) do |(name, opts), tabs|
          next if !opts.is_a?(Hash) || !%w[common form].include?(opts["admin_level"])
          tabs[opts["admin_tab"]] << name
        end

    lone_buttons =
      Dir[Rails.root.join("plugins/*/config/admin_features.yml")].flat_map do |file|
        declared = YAML.safe_load_file(file, symbolize_names: true)
        (declared[:features] || []).flat_map do |feature|
          feature[:tabs].filter_map do |tab|
            key = "#{feature.dig(:item, :id)}/#{tab[:id]}"
            switch = feature.dig(:item, :toggle_setting)
            key if tab[:route] && !tab[:settings_page] && shown[key] == [switch]
          end
        end
      end

    expect(lone_buttons).to eq([])
  end

  # A setting without `admin_tab` shows only in All settings' "No other home".
  it "gives every visible setting in a settings file a tab" do
    # Left out of the navigation on purpose; their settings stay in All settings.
    left_out = %w[discourse-cakeday discourse-narrative-bot]

    homeless =
      [
        Rails.root.join("config/site_settings.yml"),
        *Dir[Rails.root.join("plugins/*/config/settings.yml")],
      ].flat_map do |file|
        next [] if left_out.include?(File.basename(File.dirname(file, 2)))

        YAML
          .safe_load_file(file, aliases: true)
          .values
          .flat_map(&:to_a)
          .filter_map do |name, opts|
            opts = { "default" => opts } if !opts.is_a?(Hash)
            name if !opts["hidden"] && !opts["admin_tab"]
          end
      end

    expect(homeless).to eq([])
  end
end
