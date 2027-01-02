# frozen_string_literal: true

module ActiveSupportTypeExtensions
  def self.type(value, **options)
    case value
    when nil
      if options.any?
        raise ArgumentError,
              "Unknown options (#{options.keys.join(", ")}). Type options require a type."
      end
      nil
    when ::Symbol
      ActiveModel::Type.lookup(value, **options)
    when ActiveModel::Type::Value
      raise ArgumentError, "Cannot supply type options with a type instance." if options.any?
      value
    else
      raise ArgumentError,
            "Expected a type symbol or ActiveModel::Type::Value, got #{value.inspect}."
    end
  end
end
