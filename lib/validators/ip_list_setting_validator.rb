# frozen_string_literal: true

class IpListSettingValidator
  DEFAULT_MAX_ENTRIES = 100

  def self.entries(value)
    value.to_s.split(/[|,\n]/).map(&:strip).reject(&:empty?)
  end

  def self.parse(entry)
    # Ruby accepts IPv6 zone identifiers, but PostgreSQL inet does not.
    IPAddr.new(entry) if entry.exclude?("%")
  rescue IPAddr::Error
    nil
  end

  def initialize(opts = {})
    @max_entries = opts.fetch(:max_entries, DEFAULT_MAX_ENTRIES)
  end

  def valid_value?(value)
    entries = self.class.entries(value)
    @too_many = entries.size > @max_entries
    return value.blank? if entries.empty?

    !@too_many && entries.all? { |entry| self.class.parse(entry) }
  end

  def error_message
    if @too_many
      I18n.t("site_settings.errors.too_many_ip_addresses", max: @max_entries)
    else
      I18n.t("site_settings.errors.invalid_ip_address")
    end
  end
end
