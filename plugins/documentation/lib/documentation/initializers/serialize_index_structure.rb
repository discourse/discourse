# frozen_string_literal: true

module ::Documentation
  module Initializers
    class SerializeIndexStructure < Initializer
      # Topic titles can change independently of the link. Only an explicit title is an editor change.
      def self.revision_items(items)
        items&.map do |item|
          if item.key?("id")
            [item["id"], item["text"], revision_items(item["items"] || item["links"])]
          else
            title = item["text"] if !item["topic_id"] || item["custom_title"]
            [item["topic_id"], item["href"], title]
          end
        end
      end

      def self.section_count(items)
        Array(items).sum { |item| item.key?("id") ? 1 + section_count(item["items"]) : 0 }
      end

      def apply
        # An empty array also stops the client from inheriting a parent's sidebar.
        plugin.add_to_serializer(:basic_category, :doc_category_index) do
          return @documentation_sections if defined?(@documentation_sections)
          if Documentation::Categories::Types::Documentation.removed_from?(object)
            return @documentation_sections = []
          end
          index = object.doc_categories_index
          sections = Documentation::IndexSerializer.new(index, root: false).as_json&.dig(:sections)
          @documentation_sections = (index&.mode_direct? ? sections : sections.presence).as_json
        end

        plugin.add_to_serializer(:basic_category, :doc_sidebar_placement_enabled) do
          object.documentation_visual_index_active?
        end

        plugin.add_to_serializer(
          :basic_category,
          :doc_index_section_limit_reached,
          include_condition: -> { object.doc_categories_index&.mode_direct? },
        ) do
          object.doc_categories_index.sidebar_sections.size >= Documentation::Index::MAX_SECTIONS
        end

        plugin.add_to_serializer(
          :category,
          :doc_index_auto_section_id,
          include_condition: -> { scope&.is_admin? },
        ) do
          return @doc_index_auto_section_id if defined?(@doc_index_auto_section_id)
          index = object.doc_categories_index
          @doc_index_auto_section_id = index.auto_index_section&.id if index&.mode_direct?
        end

        # Public category broadcasts omit sections containing only hidden links.
        plugin.add_to_serializer(
          :category,
          :doc_index_editor_sections,
          include_condition: -> { scope&.is_admin? },
        ) do
          return @doc_index_editor_sections if defined?(@doc_index_editor_sections)
          index = object.doc_categories_index
          @doc_index_editor_sections =
            if object.documentation_visual_index_active? &&
                 index.sidebar_sections.size >
                   SerializeIndexStructure.section_count(doc_category_index)
              index.sidebar_structure(include_empty: true).as_json
            end
        end

        plugin.add_to_serializer(
          :category,
          :doc_index_hidden_link_counts,
          include_condition: -> do
            scope&.is_admin? && object.doc_categories_index&.sidebar_available? &&
              !Documentation::Categories::Types::Documentation.removed_from?(object)
          end,
        ) do
          object
            .doc_categories_index
            .hidden_links_by_section
            .transform_values(&:size)
            .reject { |_, count| count.zero? }
        end

        plugin.add_to_serializer(
          :category,
          :doc_index_revision,
          include_condition: -> { scope&.is_admin? },
        ) do
          items =
            SerializeIndexStructure.revision_items(doc_index_editor_sections || doc_category_index)
          Digest::SHA256.hexdigest([doc_index_topic_id, doc_index_auto_section_id, items].to_json)
        end
      end
    end
  end
end
