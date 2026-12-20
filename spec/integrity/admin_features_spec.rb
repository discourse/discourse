# frozen_string_literal: true

# Spike: a bundled plugin's admin page that no feature
# or tab places lands in the sidebar's "Other", which is for third-party
# plugins only.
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

  # Tabs show their settings in place (`admin_tab` in settings.yml) or open an
  # admin page by its route, so the feature's breadcrumbs and sidebar follow.
  it "has no tab that links to an admin page by URL" do
    # Rewind's only setting is a hidden upcoming change; it has no admin page.
    exceptions = %w[rewind/settings]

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

    expect(linking).to match_array(exceptions)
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
