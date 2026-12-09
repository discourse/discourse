# frozen_string_literal: true

module Documentation
  # The composer's "Optional section" picker uses this when an admin types a section name
  # instead of picking an existing one. If there's already a top level section with that name
  # (case doesn't matter) we just use it, otherwise we add a new one to the end of the sidebar.
  # It doesn't publish anything itself, since it always runs as part of a bigger change like
  # creating a topic, and whatever called it publishes the sidebar once at the end.
  class FindOrCreateSection
    include Service::Base

    params do
      attribute :category_id, :integer
      attribute :title

      before_validation { self.title = title.strip if title.is_a?(String) }

      validates :category_id, presence: true
      validates :title, presence: true, length: { maximum: SidebarSection::MAX_TITLE_LENGTH }
      validate { errors.add(:title, :invalid) unless title.is_a?(String) }
    end

    transaction do
      model :category
      policy :can_edit_index, class_name: Policy::CanEditIndex
      policy :visual_index_active, class_name: Policy::VisualIndexActive
      model :section, :find_root_section, optional: true
      only_if(:section_found) { policy :section_has_room, class_name: Policy::SectionHasRoom }
      only_if(:section_missing) do
        policy :sidebar_has_room, class_name: Policy::SidebarHasRoom
        step :create_section
      end
    end

    private

    def fetch_category(params:)
      ::Category.lock.find_by(id: params.category_id)
    end

    def find_root_section(category:, params:)
      category
        .doc_categories_index
        .sidebar_sections
        .where(parent_section_id: nil)
        .find_by("LOWER(title) = LOWER(?)", params.title)
    end

    def section_found(section:)
      section.present?
    end

    def section_missing(section:)
      section.nil?
    end

    def create_section(category:, params:)
      context[:section] = category.doc_categories_index.append_root_section!(params.title)
    end
  end
end
