# frozen_string_literal: true

# Spike (admin_new_navigation): a bundled plugin's admin page that no feature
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

  # Tabs show their settings in place (`admin_tab` in settings.yml) or open the
  # plugin's own page for that tab, never the plugin's catch-all page.
  it "has no tab that only links to its plugin's page" do
    not_fixed_yet = %w[
      blog/themes
      blog/settings
      chat/incoming-webhooks
      ads/house-ads
      ads/dfp-gam
      ads/settings
      events/holidays
      rewind/settings
      subscriptions/coupons
      subscriptions/subscriptions
      subscriptions/settings
      workflows/executions
      workflows/variables
      workflows/credentials
      workflows/data-tables
      workflows/templates
      workflows/settings
      live/recordings
      live/reports
      live/settings
    ]

    linking =
      Dir[Rails.root.join("plugins/*/config/admin_features.yml")].flat_map do |file|
        features = YAML.safe_load_file(file, symbolize_names: true)[:features] || []
        features.flat_map do |feature|
          plugin_page = "/admin/plugins/#{feature.dig(:item, :plugin)}"
          feature[:tabs]
            .select { _1[:href]&.delete_suffix("/") == plugin_page }
            .map { "#{feature.dig(:item, :id)}/#{_1[:id]}" }
        end
      end

    expect(linking).to match_array(not_fixed_yet)
  end
end
