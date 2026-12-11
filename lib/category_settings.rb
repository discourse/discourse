# frozen_string_literal: true

class CategorySettings
  InvalidEmoji = Class.new(StandardError)
  ATTRIBUTE_NAMES = %w[name slug description parent_category_id color text_color emoji icon].freeze

  def self.find_editable!(id, guardian:, require_visibility:)
    guardian.ensure_can_create!(Category)
    category = Category.find(id)
    guardian.ensure_can_see!(category) if require_visibility
    guardian.ensure_can_edit!(category)
    category
  end

  def self.normalize_attributes(values)
    attributes = values.stringify_keys.slice(*ATTRIBUTE_NAMES)
    %w[color text_color].each do |field|
      attributes[field] = attributes[field].delete_prefix("#") if attributes[field].is_a?(String)
    end

    if attributes["emoji"].present?
      attributes["emoji"] = attributes["emoji"].strip.sub(/\A:+/, "").sub(/:+\z/, "")
      raise InvalidEmoji if attributes["emoji"].blank?

      attributes["style_type"] = "emoji"
    elsif attributes["icon"].present?
      attributes["style_type"] = "icon"
    end

    attributes
  end

  def self.description(category, plain_text: false)
    return "" if plain_text && category.description.blank?

    raw = category.topic&.first_post&.raw
    if plain_text
      raw.presence || category.plain_text_description.to_s
    else
      raw || category.description_text
    end
  end
end
