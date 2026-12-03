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
    before { SiteSetting.email_custom_template = <<~HTML }
        <html lang="%{html_lang}">
          <head>%{dark_mode_meta_tags}</head>
          <body>
            <div class="preview">%{email_preview}</div>
            %{theme_email_header}
            %{email_content}
            %{theme_email_footer}
            %{dark_mode_styles}
          </body>
        </html>
      HTML

    it "keeps literal template placeholders inside inserted fragments unexpanded" do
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
      expect(rendered).to include("Body %{email_preview} %{html_lang}")
      expect(rendered).to include("Footer %{dark_mode_meta_tags} %{dark_mode_styles}")
    end
  end
end
