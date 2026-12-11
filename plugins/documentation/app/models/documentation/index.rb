# frozen_string_literal: true

module Documentation
  class Index < ActiveRecord::Base
    ENTRY_PAGE_SIZE = 50

    self.table_name = "doc_categories_indexes"

    # Sentinel value for index_topic_id indicating visual editor (direct) mode.
    # NULL = no index configured (MODE_NONE), -1 = visual editor (MODE_DIRECT),
    # positive integer = topic-based index (MODE_TOPIC).
    INDEX_TOPIC_ID_DIRECT = -1
    MAX_SECTION_DEPTH = 3
    MAX_SECTIONS = 50
    MAX_LINKS_PER_SECTION = 200

    belongs_to :category, class_name: "::Category"
    belongs_to :index_topic, -> { with_deleted }, class_name: "::Topic", optional: true

    has_many :sidebar_sections,
             -> { order(:position) },
             class_name: "Documentation::SidebarSection",
             foreign_key: :index_id,
             inverse_of: :index,
             dependent: :destroy

    validates :category_id, presence: true, uniqueness: true
    validates :index_topic_id, uniqueness: true, allow_nil: true, unless: :mode_direct?

    validate :index_topic_matches_category, if: :mode_topic?

    def self.lock_categories(category_ids)
      ::Category.where(id: category_ids).order(:id).lock.pluck(:id)
    end

    def mode_none?
      index_topic_id.nil?
    end

    def mode_direct?
      index_topic_id == INDEX_TOPIC_ID_DIRECT
    end

    def mode_topic?
      index_topic_id.present? && index_topic_id > 0
    end

    def sidebar_available?
      !mode_topic? ||
        (
          index_topic.present? && !index_topic.trashed? && !index_topic.private_message? &&
            !index_topic.shared_draft && index_topic.category_id == category_id
        )
    end

    def free_section_slots
      [MAX_SECTIONS - sidebar_sections.count, 0].max
    end

    def append_root_section!(title)
      roots = sidebar_sections.where(parent_section_id: nil)
      roots.create!(title:, position: (roots.maximum(:position) || -1) + 1)
    end

    def self.sections_for(category, guardian:)
      raise Discourse::NotFound unless guardian.can_see_category?(category)

      index = category.documentation_index
      index&.sidebar_available? ? index.sidebar_structure(include_empty: true) : []
    end

    def self.flatten_sidebar_sections(sections, parent_section_id = nil)
      sections.flat_map do |section|
        section_id = section.fetch(:id)
        entries = section[:items] || section.fetch(:links)
        [
          { type: "section", id: section_id, parent_section_id:, text: section.fetch(:text) },
          *entries.flat_map do |entry|
            if entry[:type] == "section"
              flatten_sidebar_sections([entry], section_id)
            else
              entry.merge(type: "link", section_id:)
            end
          end,
        ]
      end
    end

    def sidebar_structure(include_empty: false)
      sections = sidebar_sections.includes(sidebar_links: { topic: %i[category shared_draft] }).to_a
      sections_by_parent = sections.group_by(&:parent_section_id)
      topics_by_href = href_topics(sections.flat_map(&:sidebar_links))
      serialize_sections(
        sections_by_parent.fetch(nil, []),
        sections_by_parent,
        topics_by_href,
        include_empty:,
      ).map(&:last)
    end

    def auto_index_section
      sidebar_sections.find_by(auto_index: true)
    end

    def auto_index_enabled?
      mode_direct? && auto_index_section.present?
    end

    def matching_category_ids
      ids =
        auto_index_include_subcategories ? ::Category.subcategory_ids(category_id) : [category_id]
      TopicEligibility.categories(category_id).where(id: ids).pluck(:id)
    end

    def valid_topic(topic)
      return nil if topic.blank?
      return nil if topic.private_message?
      return nil if topic.trashed?
      return nil unless topic.visible?

      topic
    end

    def sidebar_topic_linked?(topic)
      return false if !sidebar_available?

      sidebar_links_scope.exists?(topic:) || href_only_topic_ids.include?(topic.id)
    end

    def indexed_topic_ids
      return [] if !sidebar_available?

      topic_ids = sidebar_links_scope.where.not(topic_id: nil).distinct.pluck(:topic_id)
      topic_ids | href_only_topic_ids
    end

    def hidden_links_by_section
      sections = sidebar_sections.includes(sidebar_links: { topic: %i[category shared_draft] }).to_a
      topics_by_href = href_topics(sections.flat_map(&:sidebar_links))
      sections.to_h do |section|
        [
          section.id.to_s,
          section.sidebar_links.select { |link| hidden_link?(link, topics_by_href) },
        ]
      end
    end

    def links_targeting(topic)
      sidebar_links_scope.targeting_topics([topic.id]).order(:position)
    end

    def sidebar_visible_topic(topic)
      topic = valid_topic(topic)
      return if topic.nil?

      topic if topic_category_visible?(topic)
    end

    private

    def sidebar_links_scope
      SidebarLink.where(sidebar_section: sidebar_sections.reorder(nil))
    end

    def href_only_topic_ids
      sidebar_links_scope
        .where(topic_id: nil)
        .distinct
        .pluck(:href)
        .filter_map { |href| SidebarLink.referenced_topic_id(nil, href) }
    end

    def href_topics(links)
      topic_ids_by_href =
        links
          .reject { |link| link.topic && link.href == link.topic.relative_url }
          .map(&:href)
          .uniq
          .index_with { |href| SidebarLink.referenced_topic_id(nil, href) }
          .compact
      topics_by_id =
        ::Topic
          .with_deleted
          .where(id: topic_ids_by_href.values.uniq)
          .includes(:category, :shared_draft)
          .index_by(&:id)
      topic_ids_by_href.transform_values { |topic_id| topics_by_id[topic_id] }
    end

    def serialize_sections(roots, sections, topics_by_href, include_empty:, nested: false)
      roots.filter_map do |section|
        children =
          serialize_sections(
            sections.fetch(section.id, []),
            sections,
            topics_by_href,
            include_empty:,
            nested: true,
          )
        links =
          section.sidebar_links.filter_map do |link|
            data = serialize_link(link, topics_by_href, nested: children.present?)
            [link.position, data] if data
          end
        planned_section =
          mode_direct? && section.title.present? && section.sidebar_links.empty? &&
            sections.fetch(section.id, []).empty?
        if children.empty? && links.empty? && !section.auto_index? && !include_empty &&
             !planned_section
          next
        end

        data =
          SidebarSectionSerializer.new(section, root: false, links:, children:, nested:).as_json
        [section.position, data]
      end
    end

    def serialize_link(link, topics_by_href, nested:)
      return if hidden_link?(link, topics_by_href)
      topic = link.topic
      data = SidebarLinkSerializer.new(link, root: false, topic:, nested:).as_json
      data if data[:text].present? && data[:href].present?
    end

    def hidden_link?(link, topics_by_href)
      [link.topic, topics_by_href[link.href]].compact.any? { |topic| !sidebar_visible_topic(topic) }
    end

    def topic_category_visible?(topic)
      TopicEligibility.allowed?(topic, category_id: category_id)
    end

    def index_topic_matches_category
      return if index_topic&.category_id == category_id
      errors.add(:index_topic_id, "must belong to the same category")
    end
  end
end

# == Schema Information
#
# Table name: doc_categories_indexes
#
#  id                               :bigint           not null, primary key
#  auto_index_include_subcategories :boolean          default(FALSE), not null
#  created_at                       :datetime         not null
#  updated_at                       :datetime         not null
#  category_id                      :bigint           not null
#  index_topic_id                   :bigint
#
# Indexes
#
#  idx_doc_categories_indexes_on_category_id     (category_id) UNIQUE
#  idx_doc_categories_indexes_on_index_topic_id  (index_topic_id) UNIQUE WHERE ((index_topic_id IS NOT NULL) AND (index_topic_id <> '-1'::integer))
#
