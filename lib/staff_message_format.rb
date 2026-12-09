# frozen_string_literal: true

# This is used for formatting Suspension/Silencing messages.
# It can be extended by plugins to provide custom message formats.
class StaffMessageFormat
  PRESET_REASON_SCOPE = "admin_js.admin.user.suspend_reasons"

  # Any key translated in this scope, except `custom`, counts as a preset.
  def self.preset_reason?(key)
    key.to_s.match?(/\A[a-z_]+\z/) && key != "custom" &&
      I18n.exists?("#{PRESET_REASON_SCOPE}.#{key}", :en)
  end

  def self.preset_reason(key)
    I18n.t("#{PRESET_REASON_SCOPE}.#{key}")
  end

  def self.format_preset(type, key, message, locale:)
    I18n.with_locale(locale) { new(type, preset_reason(key), message).format }
  end

  def initialize(type, reason, message = nil)
    @type = type
    @reason = reason
    @message = message

    after_initialize
  end

  # Plugins can overwrite this to munge values before formatting
  def after_initialize
  end

  # Overwrite this to change formatting
  def format
    result = +""
    result << @reason if @reason.present?
    result << "\n\n#{@message}" if @message.present?
    result
  end
end
