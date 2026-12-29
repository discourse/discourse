# frozen_string_literal: true

module ActiveSupportTypeExtensions
  # ActiveModel's boolean casts any unrecognised value to `true`. When strict,
  # those cast to `nil` instead, so inclusion validations can reject them.
  class Boolean < ActiveModel::Type::Boolean
    TRUE_VALUES =
      Set[
        true,
        1,
        "1",
        :"1",
        "t",
        :t,
        "T",
        :T,
        "true",
        :true, # rubocop:disable Lint/BooleanSymbol
        "TRUE",
        :TRUE,
        "on",
        :on,
        "ON",
        :ON
      ].freeze

    attr_reader :strict

    def initialize(strict: false, **)
      super(**)
      @strict = strict
    end

    def ==(other)
      super && strict == other.strict
    end
    alias eql? ==

    def hash
      [super, strict].hash
    end

    private

    def cast_value(value)
      return super if !strict
      return false if FALSE_VALUES.include?(value)
      return true if TRUE_VALUES.include?(value)
      nil
    end
  end
end
