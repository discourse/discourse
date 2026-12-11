# frozen_string_literal: true

class CategorySettingsSerializer < ApplicationSerializer
  attributes :id,
             :name,
             :slug,
             :description,
             :parent_category_id,
             :color,
             :text_color,
             :style_type,
             :emoji,
             :icon,
             :position,
             :topic_count,
             :can_delete,
             :updated_at

  def description
    CategorySettings.description(object)
  end

  def can_delete
    scope.can_delete?(object)
  end

  def updated_at
    object.updated_at.iso8601
  end
end
