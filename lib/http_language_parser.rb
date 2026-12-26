# frozen_string_literal: true

module HttpLanguageParser
  MAX_HEADER_LENGTH = 1024

  def self.parse(header, available_locales: I18n.available_locales)
    # Rails I18n uses underscores between the locale and the region; the request
    # headers use hyphens.
    require "http_accept_language" unless defined?(HttpAcceptLanguage)
    header = header.is_a?(String) ? header[0, MAX_HEADER_LENGTH].scrub : nil
    available_locales = available_locales.map { |locale| locale.to_s.tr("_", "-") }
    parser = HttpAcceptLanguage::Parser.new(header&.tr("_", "-"))
    matched = parser.language_region_compatible_from(available_locales)&.tr("-", "_")
    matched || SiteSetting.default_locale
  end
end
