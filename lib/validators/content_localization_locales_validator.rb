# frozen_string_literal: true

class ContentLocalizationLocalesValidator
  def self.with_settings(settings)
    previous = Thread.current[:content_localization_settings]
    database = RailsMultisite::ConnectionManagement.current_db
    Thread.current[:content_localization_settings] = settings.to_h do |setting|
      [[database, setting.name], setting.value]
    end
    yield
  ensure
    Thread.current[:content_localization_settings] = previous
  end

  def initialize(opts = {})
    @name = opts.fetch(:name, :content_localization_supported_locales)
  end

  def valid_value?(val)
    locales = setting_value(:content_localization_supported_locales).split("|")
    allowed_locales = setting_value(:allowed_user_locales)
    default_locale = setting_value(:default_locale)

    case @name
    when :content_localization_supported_locales
      locales = val.split("|")
      if locales.length > SiteSetting.content_localization_max_locales
        @error_message =
          I18n.t(
            "site_settings.errors.content_localization_locale_limit",
            max: SiteSetting.content_localization_max_locales,
          )
        return false
      end
    when :allowed_user_locales
      allowed_locales = val
    when :default_locale
      default_locale = val
    end

    return true if locales.empty?

    excluded_locales =
      locales - SiteSetting.allowed_user_locale_values(allowed_locales, default_locale:)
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

  private

  def setting_value(name)
    settings = Thread.current[:content_localization_settings] || {}
    settings.fetch([RailsMultisite::ConnectionManagement.current_db, name]) do
      SiteSetting.public_send(name)
    end
  end
end
