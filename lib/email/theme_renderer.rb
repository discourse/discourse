# frozen_string_literal: true

require "html_to_markdown"

module Email
  class ThemeRenderer
    PLACEHOLDER_PATTERN = /%\{([a-zA-Z0-9_.-]+)\}/

    attr_reader :locale, :missing_translations

    def self.branding_themes
      Theme.not_system.not_components.where(enabled: true).includes(:remote_theme)
    end

    def initialize(unsubscribe_url: nil, locale: I18n.locale, preview_theme_id: nil)
      @unsubscribe_url = unsubscribe_url.presence || "#{Discourse.base_url}/my/preferences"
      @locale = locale
      @translation_locale = locale || I18n.locale
      @theme_id =
        preview_theme_id ||
          (SiteSetting.default_theme_id if SiteSetting.enable_email_theme_header_and_footer)
      @missing_translations = []
    end

    def html_header
      fragment("header")
    end

    def html_footer
      fragment("footer")
    end

    def html(content)
      "#{html_header}#{content}#{html_footer}".html_safe
    end

    def text(content)
      header = text_fragment("header")
      footer = text_fragment("footer")
      return content if header.blank? && footer.blank?

      [header, content, footer].filter_map(&:presence).join("\n\n")
    end

    private

    def fragment(name, escape: true)
      return "" unless @theme_id&.positive?

      @fields, @translations = branding unless @fields
      @fields[name]
        .to_s
        .gsub(PLACEHOLDER_PATTERN) do |placeholder|
          key = Regexp.last_match(1)
          replacement = key == "unsubscribe_url" ? @unsubscribe_url : @translations[key]
          if replacement.nil?
            @missing_translations << key
            next placeholder
          end

          escape ? ERB::Util.html_escape(replacement.to_s) : replacement.to_s
        end
    end

    # Cache only theme data. Unsubscribe URLs belong to a single recipient.
    def branding
      Theme.get_set_cache("email_branding:#{@theme_id}:#{@translation_locale}") do
        theme = self.class.branding_themes.find_by(id: @theme_id)
        next {}, {} unless theme&.supported?

        fields =
          theme.theme_fields.where(target_id: Theme.targets[:email]).pluck(:name, :value).to_h
        keys =
          fields.values.flat_map { |value| value.scan(PLACEHOLDER_PATTERN).flatten } -
            ["unsubscribe_url"]
        next fields, {} if keys.empty?

        translations =
          I18n.with_locale(@translation_locale) do
            theme
              .translations
              .to_h { |translation| [translation.key, translation.value] }
              .slice(*keys)
          end
        [fields, translations]
      end
    end

    def text_fragment(name)
      explicit = fragment("#{name}_text", escape: false)
      return explicit if explicit.present?

      value = fragment(name)
      return if value.blank?

      document = Nokogiri::HTML5.fragment(value)
      document
        .css("header, footer, section, nav, main, article, address, figure, figcaption, hgroup")
        .each { |node| node.name = "div" }
      base = Addressable::URI.parse("#{Discourse.base_url}/")
      document
        .xpath(".//@href | .//@src")
        .each do |attribute|
          next if attribute.value.blank?
          attribute.value = base.join(attribute.value).to_s
        rescue Addressable::URI::InvalidURIError
          attribute.remove
        end
      HtmlToMarkdown.new(document.to_html).to_markdown
    end
  end
end
