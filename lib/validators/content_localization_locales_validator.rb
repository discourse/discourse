# frozen_string_literal: true

class ContentLocalizationLocalesValidator
  def initialize(opts = {})
    @opts = opts
  end

  def valid_value?(val)
    locales = val.split("|")
    if locales.length > SiteSetting.content_localization_max_locales
      @error_message =
        I18n.t(
          "site_settings.errors.content_localization_locale_limit",
          max: SiteSetting.content_localization_max_locales,
        )
      return false
    end

    excluded_locales = locales - SiteSetting.allowed_user_locale_values
    return true if excluded_locales.empty?

    @error_message =
      I18n.t(
        "site_settings.errors.content_localization_disallowed_locales",
        languages: excluded_locales.join(", "),
      )
    false
  end

  def error_message
    @error_message
  end
end
