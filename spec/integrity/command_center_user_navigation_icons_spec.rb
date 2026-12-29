# frozen_string_literal: true

RSpec.describe "command center user navigation icons" do
  it "only names icons the sprite ships" do
    source =
      File.read(
        Rails.root.join(
          "frontend/discourse/app/static/command-center/providers/user-navigation.js",
        ),
      )
    icons = source.scan(/\bicon: "([^"]+)"/).flatten.uniq

    expect(icons).not_to be_empty
    expect(icons - SvgSprite.all_icons).to be_empty
  end
end
