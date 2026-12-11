# frozen_string_literal: true

# Validates "|"-separated list site settings whose entries must each be a
# single IP address or CIDR range, e.g. "192.0.2.1|198.51.100.0/24".
class IpListSettingValidator
  SEPARATOR = /[|,\n]/
  DEFAULT_MAX_ENTRIES = 100

  def initialize(opts = {})
    @opts = opts
  end

  def valid_value?(val)
    @too_many = false
    return true if val.blank?

    entries = val.to_s.split(SEPARATOR).map(&:strip).reject(&:empty?)
    return false if entries.empty? # separator-only would deny every inheriting key

    if entries.size > max_entries
      @too_many = true
      return false
    end

    entries.all? { |entry| valid_entry?(entry) }
  end

  def error_message
    if @too_many
      I18n.t("site_settings.errors.too_many_ip_addresses", max: max_entries)
    else
      I18n.t("site_settings.errors.invalid_ip_address")
    end
  end

  private

  def max_entries
    @opts[:max_entries] || DEFAULT_MAX_ENTRIES
  end

  def valid_entry?(entry)
    return false if entry.include?("%") # zone ids cannot be stored as inet
    IPAddr.new(entry)
    true
  rescue IPAddr::Error
    false
  end
end
