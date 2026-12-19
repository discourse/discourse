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
