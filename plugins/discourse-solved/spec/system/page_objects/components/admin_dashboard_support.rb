# frozen_string_literal: true

module PageObjects
  module Components
    class AdminDashboardSupport < PageObjects::Components::Base
      SELECTOR = ".db-main [data-section-id='support']"

      def has_section?
        has_css?(SELECTOR)
      end

      def has_no_section?
        has_no_css?(SELECTOR)
      end

      def has_headline?(title, summary)
        has_css?("#{SELECTOR} .db-section__subintro h3", exact_text: title) &&
          has_css?("#{SELECTOR} .db-section__subintro p", exact_text: summary)
      end

      def has_kpi?(label)
        has_css?("#{SELECTOR} .db-section__metric-label", text: label)
      end

      def has_topic_outcome?(label, count:)
        within("#{SELECTOR} .db-support-outcomes__row", text: label) do
          has_css?(".db-support-outcomes__share", exact_text: count.to_s)
        end
      end

      def has_answerer?(label)
        has_css?("#{SELECTOR} .db-support-answerers .db-whos-posting__bar-label", text: label)
      end

      def has_response_time_bucket?(label)
        has_css?("#{SELECTOR} .db-support-response__label", text: label)
      end

      def has_category_filter?
        has_css?("#{SELECTOR} .db-support__filter")
      end

      def has_no_category_filter?
        has_no_css?("#{SELECTOR} .db-support__filter")
      end

      CATEGORY_FILTER =
        "#{SELECTOR} .db-support__filter :is(.multiple-categories-selector, .d-select-category)"

      def category_filter
        selector = CATEGORY_FILTER
        if find(selector).matches_css?(".d-select", wait: 0)
          PageObjects::Components::UiKit::DSelect.at(selector)
        else
          PageObjects::Components::SelectKit.new(selector)
        end
      end

      def expand_category_filter
        if category_filter.is_a?(PageObjects::Components::UiKit::DSelect)
          category_filter.open
        else
          category_filter.expand
        end
        self
      end

      def select_category(category)
        expand_category_filter
        if category_filter.is_a?(PageObjects::Components::UiKit::DSelect)
          category_filter.select_value(category.id)
        else
          category_filter.select_row_by_value(category.id)
        end
        self
      end

      def close_category_filter
        if category_filter.is_a?(PageObjects::Components::UiKit::DSelect)
          category_filter.close
        else
          category_filter.collapse
        end
        self
      end

      def has_selected_category?(category)
        has_css?(
          "#{CATEGORY_FILTER} #{category_choice_class(CATEGORY_FILTER)}[data-value='#{category.id}']",
        )
      end

      def has_no_selected_category?(category)
        has_no_css?(
          "#{CATEGORY_FILTER} #{category_choice_class(CATEGORY_FILTER)}[data-value='#{category.id}']",
        )
      end

      def has_selected_category_with_parent?(category)
        has_css?(
          "#{CATEGORY_FILTER} #{category_choice_class(CATEGORY_FILTER)}[data-value='#{category.id}'] " \
            ".badge-category__wrapper:has(.badge-category[data-category-id='#{category.parent_category_id}']) + " \
            ".badge-category__wrapper .badge-category[data-category-id='#{category.id}']",
        )
      end

      private

      def category_choice_class(selector)
        find(selector).matches_css?(".d-select", wait: 0) ? ".d-select__chip" : ".selected-choice"
      end
    end
  end
end
