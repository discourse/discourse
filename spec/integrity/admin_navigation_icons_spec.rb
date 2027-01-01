# frozen_string_literal: true

RSpec.describe "admin navigation icons" do
  it "only names icons the sprite ships, for core and bundled plugin features" do
    core =
      Dir[Rails.root.join("frontend/discourse/{admin,app}/lib/admin-ia*.js")].flat_map do |path|
        File.read(path).scan(/\bicon: "([^"]+)"/).flatten
      end
    plugins =
      Dir[Rails.root.join("plugins/*/config/admin_features.yml")].flat_map do |path|
        File.read(path).scan(/^\s*icon: "?([a-z0-9-]+)"?\s*$/).flatten
      end

    # A plugin's own sprite only loads with the plugin.
    own =
      Dir[Rails.root.join("plugins/*/svg-icons/*.svg")].flat_map do |path|
        File.read(path).scan(/\bid="([^"]+)"/).flatten
      end

    expect(core).not_to be_empty
    expect(plugins).not_to be_empty
    expect((core + plugins).uniq - SvgSprite.all_icons - own).to be_empty
  end
end
