# frozen_string_literal: true

RSpec.describe EmailHelper do
  describe "#email_topic_link" do
    it "respects subfolder" do
      set_subfolder "/forum"
      topic = Fabricate(:topic)
      expect(helper.email_topic_link(topic)).to include("#{Discourse.base_url_no_prefix}/forum/t")
    end
  end

  describe "#email_html_template" do
    it "keeps literal template placeholders inside inserted fragments unexpanded" do
      SiteSetting.email_custom_template = <<~HTML
        <html lang="%{html_lang}">
          <head>%{dark_mode_meta_tags}</head>
          <body>
            <div class="preview">%{email_preview}</div>
            %{theme_email_header}
            %{email_content}
            %{email_content} %{custom_slot}
            %{theme_email_footer}
            %{dark_mode_styles}
          </body>
        </html>
      HTML

      rendered =
        I18n.with_locale(:fr) do
          helper.email_html_template(
            preview: "Preview snippet",
            theme_email_header: "Header %{email_preview} %{html_lang}".html_safe,
            theme_email_footer: "Footer %{dark_mode_meta_tags} %{dark_mode_styles}".html_safe,
          ) { "Body %{email_preview} %{html_lang}".html_safe }
        end

      document = Nokogiri::HTML5.parse(rendered)

      expect(document.at_css("html")["lang"]).to eq("fr")
      expect(document.at_css(".preview").text).to include("Preview snippet")
      expect(rendered).to include("Header %{email_preview} %{html_lang}")
      expect(rendered).to include(
        "Body %{email_preview} %{html_lang}",
        "%{email_content} %{custom_slot}",
      )
      expect(rendered).to include("Footer %{dark_mode_meta_tags} %{dark_mode_styles}")
    end

    it "places, wraps, or omits theme fragments based on template placeholders" do
      header = "<div class='email-header'>ACME Corp</div>".html_safe
      footer = "<div class='email-footer'>All rights reserved</div>".html_safe

      SiteSetting.email_custom_template = <<~HTML
        <html><body>
          <div id="footer-slot">%{theme_email_footer}</div>
          <main>%{email_content}</main>
          <div id="header-slot">%{theme_email_header}</div>
        </body></html>
      HTML
      explicit_doc =
        Nokogiri::HTML5.parse(
          helper.email_html_template(theme_email_header: header, theme_email_footer: footer) do
            "Body".html_safe
          end,
        )
      expect(explicit_doc.at_css("#header-slot .email-header").text).to eq("ACME Corp")
      expect(explicit_doc.at_css("#footer-slot .email-footer").text).to eq("All rights reserved")
      expect(explicit_doc.at_css("main").text).to eq("Body")
      expect(explicit_doc.at_css("main .email-header, main .email-footer")).to be_nil

      SiteSetting.email_custom_template =
        '<html><body><main id="legacy-content">%{email_content}</main></body></html>'
      legacy_doc =
        Nokogiri::HTML5.parse(
          helper.email_html_template(theme_email_header: header, theme_email_footer: footer) do
            "Body".html_safe
          end,
        )
      expect(legacy_doc.at_css("#legacy-content .email-header").text).to eq("ACME Corp")
      expect(legacy_doc.at_css("#legacy-content .email-footer").text).to eq("All rights reserved")
      expect(legacy_doc.at_css("#legacy-content").text).to include("Body")

      SiteSetting.email_custom_template =
        "<html><body>%{theme_email_header}<main>%{email_content}</main></body></html>"
      partial_html =
        helper.email_html_template(theme_email_header: header, theme_email_footer: footer) do
          "Body".html_safe
        end
      expect(partial_html).to include("ACME Corp", "Body")
      expect(partial_html).not_to include(footer)
    end
  end

  describe "#dark_mode_styles" do
    def dark_styles
      helper.send(:dark_mode_styles)
    end

    it "uses the built-in palette when no dark scheme is configured" do
      Theme.find(SiteSetting.default_theme_id).update!(dark_color_scheme_id: nil)

      expect(dark_styles).to include("background: #151515")
      expect(dark_styles).to include("background: #222222")
      expect(dark_styles).to include("color: #dddddd")
    end

    it "uses the theme dark color scheme for the email palette" do
      scheme = Fabricate(:color_scheme)
      scheme.color_scheme_colors.create!(name: "primary", hex: "abcdef")
      scheme.color_scheme_colors.create!(name: "secondary", hex: "123456")
      scheme.color_scheme_colors.create!(name: "tertiary", hex: "654321")

      theme = Theme.find(SiteSetting.default_theme_id)
      theme.update!(dark_color_scheme_id: scheme.id)

      expect(dark_styles).to include("background: #123456")
      expect(dark_styles).to include("color: #abcdef")
      expect(dark_styles).to include(
        "background: ##{ColorMath.dark_light_diff("654321", "123456", 0.85, -0.65)}",
      )
    end
  end
end
