# frozen_string_literal: true

module DiscourseDataExplorer
  class QueryParamsType < ActiveModel::Type::Value
    def serializable?(_) = false

    def cast_value(value)
      return unless value.is_a?(Hash) && value.values.all? { valid_entry?(it) }

      value.to_h { |key, entry| [key.to_s, normalize_entry(entry)] }
    end

    private

    def valid_entry?(value)
      scalar?(value) || (value.is_a?(Array) && value.all? { scalar?(it) })
    end

    def scalar?(value) = !value.is_a?(Hash) && !value.is_a?(Array)

    def normalize_entry(value)
      case value
      when nil
        nil
      when Array
        value.map { it.nil? ? "#null" : it.to_s }.join(",")
      else
        value.to_s
      end
    end
  end
end
