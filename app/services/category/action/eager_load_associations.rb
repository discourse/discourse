# frozen_string_literal: true

class Category::Action::EagerLoadAssociations < Service::ActionBase
  option :categories, []
  option :guardian
  option :include_permissions, default: proc { false }

  ASSOCIATIONS = [
    :uploaded_logo,
    :uploaded_logo_dark,
    :uploaded_background,
    :uploaded_background_dark,
    :form_templates,
    :topic_only_relative_url,
    { category_required_tag_groups: :tag_group },
  ].freeze

  PERMISSION_ASSOCIATIONS = %i[
    category_localizations
    tag_groups
    tags
    topic_posting_review_groups
    reply_posting_review_groups
    moderating_groups
  ].freeze

  def call
    return if categories.blank?
    preload_associations
    preload_custom_fields
    preload_user_fields
  end

  private

  def preload_associations
    associations = ASSOCIATIONS.dup
    associations << :localizations if SiteSetting.content_localization_enabled
    associations.concat(PERMISSION_ASSOCIATIONS) if include_permissions
    ActiveRecord::Associations::Preloader.new(records: categories, associations:).call
  end

  def preload_custom_fields
    if include_permissions
      Category.preload_all_custom_fields(categories)
    elsif Site.preloaded_category_custom_fields.present?
      Category.preload_custom_fields(categories, Site.preloaded_category_custom_fields)
    end
  end

  def preload_user_fields
    Category.preload_user_fields!(guardian, categories)
  end
end
