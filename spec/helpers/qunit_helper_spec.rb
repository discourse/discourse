# frozen_string_literal: true

RSpec.describe QunitHelper do
  describe "#theme_tests" do
    def test_bundle_link(theme)
      controller.request.env[:resolved_theme_id] = theme.id
      Nokogiri::HTML5.fragment(helper.theme_tests).at_css("link[rel=modulepreload]")
    end

    it "marks the tests of a theme bundled with core as preinstalled" do
      link = test_bundle_link(Theme.horizon_theme)

      expect(link["data-theme-id"]).to eq(Theme.horizon_theme.id.to_s)
      expect(link["data-preinstalled"]).to eq("true")
    end

    it "does not mark the tests of an installed theme as preinstalled" do
      theme = Fabricate(:theme)

      expect(test_bundle_link(theme)["data-preinstalled"]).to eq("false")
    end
  end
end
