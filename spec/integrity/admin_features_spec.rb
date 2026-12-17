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
end
