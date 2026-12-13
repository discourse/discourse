# frozen_string_literal: true

module LanguageNames
  # How the client labels a language: its name in the interface language
  # (the site's by default), followed by its own name when that differs
  # ("French (Français)").
  def self.label(locale, interface_locale: SiteSetting.default_locale)
    name = I18n.t("js.languages.#{locale}.name", locale: interface_locale)
    native_name = LocaleSiteSetting.language_names[locale.to_s]["nativeName"]
    name == native_name ? native_name : "#{name} (#{native_name})"
  end
end
