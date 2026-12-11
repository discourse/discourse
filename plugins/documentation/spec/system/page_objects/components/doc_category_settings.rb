# frozen_string_literal: true

module PageObjects
  module Components
    class DocCategorySettings < Base
      def documentation_card
        CategoryTypeCard.new.find_type_card("documentation")
      end

      def has_documentation_card_icon?
        documentation_card.has_css?(".category-type-cards__card-icon .d-icon-book")
      end

      def fill_category_name(name)
        form.field("name").fill_in(name)
      end

      def add_documentation_type
        selector = DMenu.new(".category-type-selector")
        selector.expand
        selector.option(".category-type-selector__result.--category-type-documentation").click
      end

      def remove_documentation_type
        DMenu.new(".category-type-selector").remove_selected_option(
          I18n.t("category_types.documentation.name"),
        )
      end

      def has_index_topic_chooser?
        has_css?(".documentation-category-settings .topic-chooser")
      end

      def has_no_index_topic_chooser?
        has_no_css?(".documentation-category-settings .topic-chooser")
      end

      def has_index_topic?(topic)
        has_css?(".documentation-category-settings .selected-name", text: topic.title)
      end

      def has_no_index_topic?
        has_css?(".documentation-category-settings .topic-chooser:not(.has-selection)")
      end

      def has_editor_tab?
        has_css?(".edit-category-documentation", count: 1)
      end

      def has_no_editor_tab?
        has_no_css?(".edit-category-documentation")
      end

      def select_index_topic(topic)
        chooser = SelectKit.new(".documentation-category-settings .topic-chooser")
        chooser.expand
        chooser.search(topic.id)
        chooser.select_row_by_value(topic.id)
      end

      def clear_index_topic
        find(".documentation-category-settings .btn-clear").click
      end

      def change_featured_topic_count(count)
        fill_in("num_featured_topics", with: count)
      end

      private

      def form
        FormKit.new(".form-kit")
      end
    end
  end
end
