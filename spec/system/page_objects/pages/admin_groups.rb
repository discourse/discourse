# frozen_string_literal: true

module PageObjects
  module Pages
    class AdminGroups < AdminBase
      NAMES = ".admin-groups-list .admin-list__name"

      def visit
        page.visit("/admin/groups")
        self
      end

      def search(filter)
        find(".d-filter-controls__input").fill_in(with: filter)
        self
      end

      def has_groups?(groups)
        page.has_css?(NAMES, count: groups.length, wait: 5) &&
          all(NAMES, wait: 5).map(&:text) == groups
      end

      def filter_by_badge(group_name)
        find(".admin-groups-list__row[data-item-id='#{group_name}'] .admin-groups-list__type").click
        self
      end

      def has_no_groups?
        page.has_no_css?(NAMES)
      end
    end
  end
end
