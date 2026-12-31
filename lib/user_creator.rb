# frozen_string_literal: true

class UserCreator
  def self.clean_custom_field_values(field, field_values)
    return field_values if field_values.nil? || field_values.empty?

    if field.field_type == "dropdown"
      field.accepted_values(field_values).first
    elsif field.field_type == "multiselect"
      field.accepted_values(field_values)
    else
      field_values
    end
  end
end
