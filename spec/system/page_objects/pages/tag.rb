# frozen_string_literal: true

module PageObjects
  module Pages
    class Tag < PageObjects::Pages::Base
      def visit_tag(tag)
        page.visit "/tag/#{tag.slug_for_url}/#{tag.id}"
        self
      end

      def tag_info_btn
        find("#show-tag-info")
      end

      def has_tag_info_btn?
        has_css?("#show-tag-info")
      end

      def has_no_tag_info_btn?
        has_no_css?("#show-tag-info")
      end

      def edit_tag_btn
        find("#edit-tag")
      end

      def has_edit_tag_btn?
        has_css?("#edit-tag")
      end

      def has_no_edit_tag_btn?
        has_no_css?("#edit-tag")
      end

      def has_no_tag?(name)
        has_no_css?(".tag-box", text: name)
      end

      # A DSelect driver when the new select controls render the tag drop, a select-kit one
      # otherwise.
      def tags_dropdown
        if has_css?(".tag-drop, .d-select-tag-filter") && has_css?(".d-select-tag-filter", wait: 0)
          PageObjects::Components::UiKit::DSelect.at(".d-select-tag-filter")
        else
          PageObjects::Components::SelectKit.new(".select-kit.tag-drop")
        end
      end
    end
  end
end
