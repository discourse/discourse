# frozen_string_literal: true

module JsonApiKit
  class ValidationError < Error
    def initialize(error)
      @error = error
      super(detail)
    end

    def status = "422"

    def title = "Invalid input"

    def detail = error.full_message

    private

    attr_reader :error
  end
end
