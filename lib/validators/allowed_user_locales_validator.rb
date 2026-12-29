# frozen_string_literal: true

class AllowedUserLocalesValidator
  def initialize(opts = {})
    @opts = opts
  end

  def valid_value?(val)
    @excluded_locales =
      SiteSetting.content_localization_supported_locales.split("|") -
        SiteSetting.allowed_user_locale_values(val)
    @excluded_locales.empty?
  end

  def error_message
    I18n.t(
      "site_settings.errors.allowed_user_locales_translation_conflict",
      languages: @excluded_locales.join(", "),
    )
  end
end
