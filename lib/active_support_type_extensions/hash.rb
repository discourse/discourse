# frozen_string_literal: true

module ActiveSupportTypeExtensions
  class Hash < ActiveModel::Type::Value
    def serializable?(_)
      false
    end

    def cast_value(value)
      value if value.is_a?(::Hash)
    end
  end
end
