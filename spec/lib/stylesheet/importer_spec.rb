# frozen_string_literal: true

require "stylesheet/importer"

RSpec.describe Stylesheet::Importer do
  def compile_css(name, options = {})
    Stylesheet::Compiler.compile_asset(name, options)[0]
  end

  describe "#font" do
    it "includes font variable" do
      default_font = ":root{--font-family: Inter, Arial, sans-serif}"
      expect(compile_css("color_definitions")).to include(default_font)
      expect(compile_css("embed")).to include(default_font)
      expect(compile_css("publish")).to include(default_font)
    end

    it "includes separate body and heading font declarations" do
      base_font = DiscourseFonts.fonts[2]
      heading_font = DiscourseFonts.fonts[3]

      SiteSetting.base_font = base_font[:key]
      SiteSetting.heading_font = heading_font[:key]

      expect(compile_css("color_definitions")).to include(
        ":root{--font-family: #{base_font[:stack]}}",
      ).and include(":root{--heading-font-family: #{heading_font[:stack]}}")

      set_cdn_url("http://cdn.localhost")

      # uses CDN and includes cache-breaking param
      expect(compile_css("color_definitions")).to include(
        "http://cdn.localhost/fonts/#{base_font[:variants][0][:filename]}?v=#{DiscourseFonts::VERSION}",
      ).and include(
              "http://cdn.localhost/fonts/#{heading_font[:variants][0][:filename]}?v=#{DiscourseFonts::VERSION}",
            )
    end

    it "declares font faces once when the body and heading fonts match" do
      inter = DiscourseFonts.fonts.find { |font| font[:key] == "inter" }
      faces = (inter[:subset_variants].presence || inter[:variants]).size

      expect(compile_css("color_definitions").scan("/fonts/InterVariable").size).to eq(faces)
    end

    it "includes all fonts in wizard" do
      expect(compile_css("wizard").scan(/\.body-font-/).count).to eq(DiscourseFonts.fonts.count)

      expect(compile_css("wizard").scan(/\.heading-font-/).count).to eq(DiscourseFonts.fonts.count)

      expect(compile_css("wizard").scan(/@font-face/).count).to eq(
        DiscourseFonts.fonts.sum do |font|
          (font[:subset_variants].presence || font[:variants]).to_a.size
        end,
      )
    end
  end

  describe "#font_css" do
    it "emits subset files in order with their Unicode ranges" do
      font = {
        name: "Test",
        variants: [{ filename: "full.woff2", format: "woff2", weight: "100 900" }],
        subset_variants: [
          { filename: "ext.woff2", format: "woff2", weight: "100 900", unicode_range: "U+0-24F" },
          { filename: "latin.woff2", format: "woff2", weight: "100 900", unicode_range: "U+0-FF" },
        ],
      }

      css = described_class.new({}).font_css(font)
      # Browsers resolve overlapping ranges to the last matching face.
      expect(css).to match(
        /ext\.woff2.*unicode-range: U\+0-24F;.*latin\.woff2.*unicode-range: U\+0-FF;/m,
      )
      expect(css).not_to include("full.woff2")
      expect(css).not_to include("font-display")
    end

    it "sets font-display only on variants that declare it" do
      font = {
        name: "Test",
        subset_variants: [
          { filename: "ext.woff2", format: "woff2", weight: "100 900", font_display: "swap" },
          { filename: "latin.woff2", format: "woff2", weight: "100 900" },
        ],
      }

      css = described_class.new({}).font_css(font)
      faces = css.split("@font-face").reject(&:blank?)
      expect(faces.map { |face| face[/font-display: (\w+);/, 1] }).to eq(["swap", nil])
      expect(css).not_to include("unicode-range")
    end

    it "falls back to the full font files when no subsets are listed" do
      font = {
        name: "Test",
        variants: [{ filename: "full.woff2", format: "woff2", weight: "100 900" }],
        subset_variants: [],
      }

      expect(described_class.new({}).font_css(font)).to include("full.woff2")
    end
  end

  describe "#import_color_definitions" do
    let(:input_scss) { ':root{--custom-color: green;--core-color: #{$primary}}' }
    let(:output_scss) { ":root{--custom-color: green;--core-color: #222}" }
    let(:scss_child) do
      "$navy: #000080; :root{--custom-color: red; --custom-color-rgb: \#{hexToRGB($navy)}}"
    end

    let(:theme) do
      Fabricate(:theme).tap do |t|
        t.set_field(target: :common, name: "color_definitions", value: input_scss)
        t.save!
      end
    end

    let(:child) do
      Fabricate(:theme, component: true, name: "Child Theme").tap do |t|
        t.set_field(target: :common, name: "color_definitions", value: scss_child)
        t.save!
      end
    end

    it "includes color definitions from the theme" do
      styles = Stylesheet::Importer.new({ theme_id: theme.id }).import_color_definitions
      expect(styles).to include(output_scss)
    end

    it "includes color definitions from components" do
      theme.add_relative_theme!(:child, child)
      theme.save!

      styles = Stylesheet::Importer.new({ theme_id: theme.id }).import_color_definitions
      expect(styles).to include("Color definitions from Child Theme")
      expect(styles).to include("--custom-color: red")
      expect(styles).to include("--custom-color-rgb: 0, 0, 128")
    end

    it "includes default theme color definitions" do
      SiteSetting.default_theme_id = theme.id
      styles = Stylesheet::Importer.new({}).import_color_definitions
      expect(styles).to include(output_scss)
    end
  end

  describe "#import_wcag_overrides" do
    it "does nothing for a regular scheme" do
      scheme = ColorScheme.create_from_base(name: "Regular")
      expect(Stylesheet::Importer.new({ color_scheme_id: scheme.id }).import_wcag_overrides).to eq(
        "",
      )
    end

    it "includes WCAG overrides for a WCAG-based scheme" do
      scheme =
        ColorScheme.create_from_base(
          name: "WCAG New",
          base_scheme_id: ColorScheme::NAMES_TO_ID_MAP["WCAG Dark"],
        )
      expect(Stylesheet::Importer.new({ color_scheme_id: scheme.id }).import_wcag_overrides).to eq(
        "@import \"wcag\";",
      )
    end
  end
end
