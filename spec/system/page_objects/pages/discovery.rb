# frozen_string_literal: true

module PageObjects
  module Pages
    class Discovery < PageObjects::Pages::Base
      def topic_list
        Components::TopicList.new
      end

      def topic_list_header
        Components::TopicListHeader.new
      end

      def category_drop
        breadcrumb_category_drop(".category-breadcrumb li:first-of-type")
      end

      def subcategory_drop
        breadcrumb_category_drop(".category-breadcrumb li:nth-of-type(2)")
      end

      # A DSelect driver when the new select controls render the tag drop, a select-kit one
      # otherwise.
      def tag_drop
        selector = ".category-breadcrumb :is(.tag-drop, .d-select-tag-filter:not(.--multiple))"
        if has_css?(selector) && has_css?("#{selector}.d-select", wait: 0)
          Components::UiKit::DSelect.at(
            ".category-breadcrumb .d-select-tag-filter:not(.--multiple)",
          )
        else
          Components::SelectKit.new(".category-breadcrumb .tag-drop")
        end
      end

      def nav_item(name)
        find("#navigation-bar .nav-item_#{name}")
      end

      private

      def breadcrumb_category_drop(item)
        if find("#{item} :is(.category-drop, .d-select-category-filter)").matches_css?(
             ".d-select",
             wait: 0,
           )
          Components::UiKit::DSelect.at("#{item} .d-select-category-filter")
        else
          Components::SelectKit.new("#{item} .category-drop")
        end
      end
    end
  end
end
