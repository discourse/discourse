# frozen_string_literal: true

module PageObjects
  module Pages
    class ReviewIndex < PageObjects::Pages::Base
      def visit
        page.visit("/review")
        self
      end

      def filter_by_type(name)
        select_filter("review-filter-type-label", name)
      end

      def filter_by_reason(name)
        select_filter("review-filter-score-type-label", name)
      end

      def filter_by_claimed_by(username)
        select = filter_select("review-filter-claimed-by-label")
        if select.is_a?(PageObjects::Components::UiKit::DSelect)
          select.search(username)
          select.select(username)
        else
          select.expand
          select.search(username)
          select.select_row_by_value(username)
        end
        self
      end

      def has_reason?(name)
        select = filter_select("review-filter-score-type-label")
        return select.has_name?(name) if select.is_a?(PageObjects::Components::UiKit::DSelect)

        select.has_selected_name?(name)
      end

      def expand_filters
        find(".expand-secondary-filters").click
      end

      def submit_filters
        find(".reviewable-filters-actions .refresh").click
      end

      private

      def select_filter(label_id, name)
        select = filter_select(label_id)
        if select.is_a?(PageObjects::Components::UiKit::DSelect)
          select.select_by_name(name)
        else
          select.select_row_by_name(name)
        end
        self
      end

      def filter_select(label_id)
        selector = "##{label_id} ~ .d-select, ##{label_id} ~ .select-kit"
        if find(selector).matches_css?(".d-select", wait: 0)
          PageObjects::Components::UiKit::DSelect.at("##{label_id} ~ .d-select")
        else
          PageObjects::Components::SelectKit.new("##{label_id} ~ .select-kit")
        end
      end
    end
  end
end
