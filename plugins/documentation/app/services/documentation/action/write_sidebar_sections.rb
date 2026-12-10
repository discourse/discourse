# frozen_string_literal: true

module Documentation
  module Action
    # This is what actually saves the sidebar from the visual editor. Sections are updated in
    # place so they keep their IDs, since the composer's section picker and the sidebar revision
    # both rely on them. Visible links get recreated from whatever the editor sent. Hidden links
    # (topics that are unlisted or moved somewhere private right now) never make it to the
    # editor, so we keep those where they were. Anything the editor removed gets deleted.
    class WriteSidebarSections < Service::ActionBase
      option :index
      option :sections
      option :hidden_links

      def call
        load_link_attributes
        delete_visible_links!
        free_section_positions!
        # update_all skips loaded records, so reload them before reusing any.
        @existing_sections = index.sidebar_sections.reload.index_by(&:id).freeze
        @written_section_ids = []
        sections.each_with_index do |section, position|
          write_section(section, parent: nil, position:)
        end
        destroy_unwritten_sections!
        # Callers read the new tree through the association.
        index.sidebar_sections.reset
        index.touch
      end

      private

      # Visible links are recreated on every save. A title that matches its topic's
      # title isn't custom, and links the auto-indexer added stay marked as long as
      # the sidebar still has an automatic section.
      def load_link_attributes
        @topic_titles = ::Topic.where(id: section_topic_ids(sections).uniq).pluck(:id, :title).to_h
        @previously_auto_indexed_topic_ids =
          if sections.any? { |section| section[:auto_index] }
            SidebarLink.auto_indexed.where(sidebar_section: sections_scope).pluck(:topic_id).to_set
          else
            Set.new
          end
      end

      def delete_visible_links!
        SidebarLink
          .where(sidebar_section: sections_scope)
          .where.not(id: hidden_links.values.flatten.map(&:id))
          .delete_all
      end

      # Positions are unique per parent (idx_doc_categories_sections_on_parent_and_position).
      # Negating them first stops a section moving into a slot a sibling hasn't left yet.
      def free_section_positions!
        index.sidebar_sections.update_all("position = -position - 1")
      end

      def write_section(section, parent:, position:)
        record = @existing_sections[section[:id]] || index.sidebar_sections.build
        record.update!(
          title: section[:title],
          parent_section: parent,
          position:,
          auto_index: section[:auto_index],
        )
        @written_section_ids << record.id

        items_with_hidden_links(record, section[:items]).each_with_index do |item, item_position|
          if item.is_a?(SidebarLink)
            item.update!(position: item_position) if item.position != item_position
          elsif section?(item)
            write_section(item, parent: record, position: item_position)
          else
            create_link!(record, item, item_position)
          end
        end
      end

      # Hidden links keep their old slot, or move to the end if the section is now shorter.
      def items_with_hidden_links(record, items)
        hidden_links
          .fetch(record.id.to_s, [])
          .each_with_object(items.dup) do |link, merged|
            merged.insert([link.position, merged.length].min, link)
          end
      end

      def create_link!(section, link, position)
        title = link[:title]
        title = nil if link[:topic_id] && title == @topic_titles[link[:topic_id]]
        section.sidebar_links.create!(
          **link.slice(:href, :topic_id),
          title:,
          position:,
          auto_indexed: @previously_auto_indexed_topic_ids.include?(link[:topic_id]),
        )
      end

      # Sections missing from the editor's tree were removed, along with their hidden links.
      def destroy_unwritten_sections!
        index.sidebar_sections.where.not(id: @written_section_ids).destroy_all
      end

      def section_topic_ids(tree)
        tree.flat_map do |section|
          section[:items].flat_map do |item|
            section?(item) ? section_topic_ids([item]) : Array(item[:topic_id])
          end
        end
      end

      def section?(item)
        item.key?(:items)
      end

      def sections_scope
        index.sidebar_sections.reorder(nil)
      end
    end
  end
end
