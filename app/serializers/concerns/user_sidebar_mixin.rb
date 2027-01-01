# frozen_string_literal: true

module UserSidebarMixin
  include NavigationMenuTagsMixin

  def attributes(*args)
    return super if @sidebar_serialization_cache

    begin
      @sidebar_serialization_cache = {}
      super
    ensure
      @sidebar_serialization_cache = nil
    end
  end

  def sidebar_tags
    if @sidebar_serialization_cache
      @sidebar_serialization_cache[:sidebar_tags] ||= fetch_sidebar_tags
    else
      fetch_sidebar_tags
    end
  end

  def display_sidebar_tags
    sidebar_tags.present? || Tag.browsable(scope).exists?
  end

  def include_display_sidebar_tags?
    include_sidebar_tags?
  end

  def include_sidebar_tags?
    SiteSetting.tagging_enabled
  end

  def sidebar_category_ids
    object.secured_sidebar_category_ids(scope, category_ids: sidebar_section_link_ids("Category"))
  end

  private

  def fetch_sidebar_tags
    serialize_tags(object.visible_sidebar_tags(scope, tag_ids: sidebar_section_link_ids("Tag")))
  end

  def sidebar_section_link_ids(linkable_type)
    return nil unless @sidebar_serialization_cache

    @sidebar_serialization_cache[:link_ids] ||= begin
      types = include_sidebar_tags? ? %w[Category Tag] : ["Category"]
      links = types.index_with { [] }
      SidebarSectionLink
        .where(user_id: object.id, linkable_type: types)
        .pluck(:linkable_type, :linkable_id)
        .each { |type, id| links[type] << id }
      links
    end

    @sidebar_serialization_cache[:link_ids][linkable_type]
  end
end
