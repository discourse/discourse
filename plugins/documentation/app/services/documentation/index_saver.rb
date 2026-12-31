# frozen_string_literal: true

module Documentation
  class IndexSaver
    include Service::Base

    options { attribute :publish_changes, :boolean, default: true }

    params do
      attribute :category_id, :integer
      attribute :sections
      attribute :force_direct, :boolean, default: false

      validates :category_id, presence: true

      def sections_error(auto_index_section_id:, hidden_links:)
        return if sections.nil?
        return invalid_sections unless sections.is_a?(Array)

        validate_sections(
          sections,
          1,
          { sections: 0, ids: Set.new },
          auto_index_section_id,
          hidden_links,
        )
      end

      def built_sections(auto_index_section_id:, hidden_links:)
        roots = (sections || []).map(&:symbolize_keys)
        auto_index_position =
          if auto_index_section_id
            roots.index { |section| section[:id].to_s == auto_index_section_id.to_s }
          end

        roots.filter_map.with_index do |section, position|
          build_section(
            section,
            allow_untitled: position.zero?,
            hidden_links:,
            auto_index: position == auto_index_position,
          )
        end
      end

      def referenced_topic_ids(items)
        items
          .flat_map do |item|
            if item.key?(:items)
              referenced_topic_ids(item[:items])
            else
              [item[:topic_id], Documentation::Url.extract_topic_id_from_url(item[:href])]
            end
          end
          .compact
          .uniq
      end

      private

      def invalid_sections
        I18n.t("documentation.errors.invalid_sections")
      end

      def section_items(section)
        return section[:items] if section.key?(:items)

        links = section[:links] || []
        return unless links.is_a?(Array) && links.all?(Hash)

        links.map { |link| link.symbolize_keys.merge(type: "link") }
      end

      def validate_sections(sections, depth, counts, auto_index_section_id, hidden_links)
        if depth > Documentation::Index::MAX_SECTION_DEPTH
          return(
            I18n.t(
              "documentation.errors.section_depth_limit",
              max: Documentation::Index::MAX_SECTION_DEPTH,
            )
          )
        end

        sections.each do |raw_section|
          return invalid_sections unless raw_section.is_a?(Hash)
          if (counts[:sections] += 1) > Documentation::Index::MAX_SECTIONS
            return(
              I18n.t(
                "documentation.errors.too_many_sections",
                max: Documentation::Index::MAX_SECTIONS,
              )
            )
          end

          section = raw_section.symbolize_keys
          id = section[:id]
          if !id.nil? && (!hidden_links.key?(id.to_s) || !counts[:ids].add?(id.to_s))
            return invalid_sections
          end
          items = section_items(section)
          return invalid_sections unless items.is_a?(Array) && items.all?(Hash)
          items = items.map(&:symbolize_keys)
          unless items.all? { |item| %w[link section].include?(item[:type]) }
            return invalid_sections
          end

          children, links = items.partition { |item| item[:type] == "section" }
          if auto_index_section_id && section[:id].to_s == auto_index_section_id.to_s
            return I18n.t("documentation.errors.auto_index_section_must_be_at_root") if depth > 1
            if children.present?
              return I18n.t("documentation.errors.auto_index_section_cannot_have_subsections")
            end
          end

          if links.size + Array(hidden_links[id.to_s]).size >
               Documentation::Index::MAX_LINKS_PER_SECTION
            return(
              I18n.t(
                "documentation.errors.too_many_links",
                max: Documentation::Index::MAX_LINKS_PER_SECTION,
              )
            )
          end

          if (depth > 1 || children.present?) && section[:title].to_s.strip.blank?
            return invalid_sections
          end

          if children.present? &&
               (
                 error =
                   validate_sections(
                     children,
                     depth + 1,
                     counts,
                     auto_index_section_id,
                     hidden_links,
                   )
               )
            return error
          end
        end
        nil
      end

      def build_section(section, hidden_links:, allow_untitled: false, auto_index: false)
        title = section[:title].to_s.strip.first(SidebarSection::MAX_TITLE_LENGTH)
        return if title.blank? && !allow_untitled

        items =
          section_items(section).filter_map do |raw_item|
            item = raw_item.symbolize_keys
            item[:type] == "section" ? build_section(item, hidden_links:) : build_link(item)
          end

        if items.blank? && !auto_index && hidden_links[section[:id].to_s].blank? &&
             !(title.present? && section_items(section).empty?)
          return
        end

        { id: section[:id]&.to_i, title:, items:, auto_index: }
      end

      def build_link(link)
        title = link[:title].to_s.strip.first(SidebarLink::MAX_TITLE_LENGTH).presence
        href = link[:href].to_s.strip.first(SidebarLink::MAX_HREF_LENGTH)
        return if href.blank?

        topic_id = SidebarLink.referenced_topic_id(link[:topic_id].presence&.to_i, href)
        return if title.blank? && topic_id.blank?

        { title:, href:, topic_id: }
      end
    end

    transaction do
      model :category
      model :index, optional: true
      policy :not_topic_managed
      model :auto_index_section, optional: true
      model :hidden_links, optional: true
      step :parse_and_validate_sections
      model :built_sections, :build_sections, optional: true
      step :validate_topic_visibility

      only_if(:removing_index) { step :remove_index }
      only_if(:saving_sections) do
        model :saved_index, :save_index
        step :replace_sections
      end
    end

    only_if(:should_publish_changes) { step :publish_changes }
    model :index_structure, :build_response, optional: true

    private

    def fetch_category(params:)
      ::Category.lock.find_by(id: params.category_id)
    end

    def fetch_index(category:)
      Documentation::Index.find_by(category: category)
    end

    def not_topic_managed(index:, params:)
      index.nil? || !index.mode_topic? || params.force_direct
    end

    def fetch_auto_index_section(index:)
      index.auto_index_section if index&.mode_direct?
    end

    def fetch_hidden_links(index:)
      index&.hidden_links_by_section || {}
    end

    def parse_and_validate_sections(params:, auto_index_section:, hidden_links:)
      error = params.sections_error(auto_index_section_id: auto_index_section&.id, hidden_links:)
      fail!(error) if error
    end

    def build_sections(params:, auto_index_section:, hidden_links:)
      params.built_sections(auto_index_section_id: auto_index_section&.id, hidden_links:)
    end

    def validate_topic_visibility(params:, built_sections:, category:)
      topics =
        ::Topic
          .with_deleted
          .where(id: params.referenced_topic_ids(built_sections))
          .includes(:category, :shared_draft)
      unless topics.all? { |topic| TopicEligibility.allowed?(topic, category_id: category.id) }
        fail!(I18n.t("documentation.errors.private_topic"))
      end
    end

    def removing_index(built_sections:, index:)
      built_sections.empty? && index.present?
    end

    def remove_index(index:, category:)
      index.destroy!
      category.association(:documentation_index).reset
    end

    def saving_sections(built_sections:)
      built_sections.present?
    end

    def save_index(category:, index:)
      index_topic_id = Index::INDEX_TOPIC_ID_DIRECT
      return Index.create(category:, index_topic_id:) if index.nil?

      index.update(index_topic_id:)
      index
    end

    def replace_sections(built_sections:, saved_index:, hidden_links:)
      Action::WriteSidebarSections.call(index: saved_index, sections: built_sections, hidden_links:)
    end

    def should_publish_changes(built_sections:, index:, options:)
      options.publish_changes && (built_sections.present? || index&.destroyed?)
    end

    def publish_changes(category:)
      Documentation::Action::PublishSidebarChanges.call(category_ids: [category.id])
    end

    def build_response(category:)
      index = Documentation::Index.find_by(category:)
      Documentation::IndexSerializer
        .new(index, root: false, include_empty: true)
        .as_json
        &.dig(:sections)
        &.as_json
    end
  end
end
