# frozen_string_literal: true

RSpec.describe Email::DarkModePalette do
  fab!(:user)

  def dark_scheme
    scheme = Fabricate(:color_scheme)
    scheme.color_scheme_colors.create!(name: "primary", hex: "eeeeee")
    scheme.color_scheme_colors.create!(name: "secondary", hex: "0a0a0a")
    scheme.color_scheme_colors.create!(name: "tertiary", hex: "0099e0")
    scheme
  end

  describe "#colors" do
    it "returns the fallback palette when no dark scheme is configured" do
      Theme.find(SiteSetting.default_theme_id).update!(dark_color_scheme_id: nil)
      fallback_link =
        ColorMath.scale_color_lightness("006699", described_class::FALLBACK_LINK_LIGHTEN)

      expect(described_class.colors).to eq(described_class::FALLBACK.merge(link: fallback_link))
    end

    it "derives the palette from the default theme's dark color scheme" do
      theme = Theme.find(SiteSetting.default_theme_id)
      theme.update!(dark_color_scheme_id: dark_scheme.id)

      colors = described_class.colors

      expect(colors[:body]).to eq("0a0a0a")
      expect(colors[:text]).to eq("eeeeee")
      expect(colors[:page]).to eq(ColorMath.scale_color_lightness("0a0a0a", -0.3))
      expect(colors[:border]).to eq(ColorMath.dark_light_diff("eeeeee", "0a0a0a", 0.70, -0.45))
      expect(colors[:surface]).to eq(ColorMath.dark_light_diff("eeeeee", "0a0a0a", 0.90, -0.78))
      expect(colors[:link]).to eq("0099e0")
      expect(colors[:accent]).to eq(ColorMath.dark_light_diff("0099e0", "0a0a0a", 0.85, -0.65))
    end

    it "prefers the user's dark scheme over the theme default" do
      theme_scheme = dark_scheme
      user_scheme = dark_scheme
      user_scheme.color_scheme_colors.update_all(hex: "123456")
      user.user_option.update!(dark_scheme_id: user_scheme.id)

      theme = Theme.find(SiteSetting.default_theme_id)
      theme.update!(dark_color_scheme_id: theme_scheme.id)

      expect(described_class.colors(user: user)[:body]).to eq("123456")
    end
  end
end
