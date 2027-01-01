# frozen_string_literal: true

class BasicCategorySerializer < ApplicationSerializer
  include BasicCategoryAttributes
  attributes :id,
             :name,
             :color,
             :text_color,
             :style_type,
             :icon,
             :emoji,
             :slug,
             :topic_count,
             :post_count,
             :position,
             :description,
             :description_mode,
             :description_text,
             :description_excerpt,
             :topic_url,
             :read_restricted,
             :permission,
             :parent_category_id,
             :notification_level,
             :can_edit,
             :can_manage_private_space,
             :can_create_private_subcategory,
             :topic_template,
             :topic_title_placeholder,
             :has_children,
             :subcategory_count,
             :sort_order,
             :sort_ascending,
             :show_subcategory_list,
             :num_featured_topics,
             :default_view,
             :subcategory_list_style,
             :default_top_period,
             :default_list_filter,
             :minimum_required_tags,
             :navigate_to_first_post_after_read,
             :custom_fields

  has_one :uploaded_logo, embed: :object, serializer: CategoryUploadSerializer
  has_one :uploaded_logo_dark, embed: :object, serializer: CategoryUploadSerializer
  has_one :uploaded_background, embed: :object, serializer: CategoryUploadSerializer
  has_one :uploaded_background_dark, embed: :object, serializer: CategoryUploadSerializer

  def include_parent_category_id?
    parent_category_id
  end

  def description_text
    if object.uncategorized?
      I18n.t("category.uncategorized_description", locale: SiteSetting.default_locale)
    else
      object.description_text
    end
  end

  def description_excerpt
    if object.uncategorized?
      I18n.t("category.uncategorized_description", locale: SiteSetting.default_locale)
    else
      object.description_excerpt
    end
  end

  def name
    category_name
  end

  def description
    category_description
  end

  def can_edit
    true
  end

  def include_can_edit?
    scope && scope.can_edit?(object)
  end

  def can_manage_private_space
    true
  end

  def include_can_manage_private_space?
    scope&.can_manage_category_private_space?(object)
  end

  def can_create_private_subcategory
    true
  end

  # Only a hint for the UI; the creation service re-checks the parent and the
  # new child's effective access before committing.
  def include_can_create_private_subcategory?
    scope&.can_create_private_subcategory?(object)
  end

  def notification_level
    object.notification_level
  end

  def custom_fields
    object.preloaded_custom_fields
  end

  def include_custom_fields?
    custom_fields.present?
  end
end
