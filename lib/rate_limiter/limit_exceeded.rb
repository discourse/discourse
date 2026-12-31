# frozen_string_literal: true

class RateLimiter
  def self.time_left(available_in)
    if available_in <= 3
      I18n.t("rate_limiter.short_time")
    elsif available_in < 1.minute.to_i
      I18n.t("rate_limiter.seconds", count: available_in)
    elsif available_in < 1.hour.to_i
      I18n.t("rate_limiter.minutes", count: (available_in / 1.minute.to_i))
    else
      I18n.t("rate_limiter.hours", count: (available_in / 1.hour.to_i))
    end
  end

  # A rate limit has been exceeded.
  class LimitExceeded < StandardError
    attr_reader :type, :available_in, :error_code

    def initialize(available_in, type = nil, error_code = nil)
      @available_in = available_in
      @type = type
      @error_code = error_code
    end

    def time_left
      @time_left ||= RateLimiter.time_left(@available_in)
    end

    def description
      by_type_description || I18n.t("rate_limiter.too_many_requests", time_left: time_left)
    end

    private

    def by_type_description
      type_str = @type.to_s
      return if !type_str.ascii_only? || type_str.blank?

      type_key = type_str.tr("-", "_")
      return if !known_type?(type_key)

      I18n.t("rate_limiter.by_type.#{type_key}", time_left: time_left, default: "").presence
    end

    def known_type?(type_key)
      return false if !I18n.exists?("rate_limiter.by_type", :en)

      by_type = I18n.translate_no_override("rate_limiter.by_type", locale: :en)
      by_type.is_a?(Hash) &&
        by_type.any? { |key, value| key.to_s == type_key && value.is_a?(String) }
    end
  end
end
