# frozen_string_literal: true

module JsonApiKit
  class TooManyRequests < Error
    def initialize(detail = "You have made too many requests.", retry_after: nil, error_code: nil)
      @retry_after = retry_after
      @error_code = error_code
      super(detail)
    end

    def status = "429"

    def title = "Too many requests"

    def headers
      {
        "Retry-After" => retry_after&.to_s,
        "Discourse-Rate-Limit-Error-Code" => error_code,
      }.compact
    end

    private

    attr_reader :retry_after, :error_code
  end
end
