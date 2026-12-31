# frozen_string_literal: true

class UserCreator
  def self.clean_custom_field_values(field, field_values)
    return field_values if field_values.nil? || field_values.empty?

    if field.field_type == "dropdown"
      Array.wrap(field_values).find { |value| field.accepts_value?(value) }
    elsif field.field_type == "multiselect"
      Array.wrap(field_values).select { |value| field.accepts_value?(value) }
    else
      field_values
    end
  end
end
