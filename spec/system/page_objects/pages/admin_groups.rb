# frozen_string_literal: true

module PageObjects
  module Pages
    class AdminGroups < AdminBase
      LISTED_NAMES = ".admin-groups-list .admin-list__name"

      def visit
        page.visit("/admin/groups")
        self
      end

      def search(filter)
        find(".groups-header-filters input").fill_in(with: filter)
        self
      end

      def has_groups?(groups)
        page.has_css?(".group-info-name", count: groups.length, wait: 5) &&
          all(".group-info-name", wait: 5).map(&:text) == groups
      end

      def has_no_groups?
        page.has_no_css?(".group-info-name")
      end

      def search_list(filter)
        find(".d-filter-controls__input").fill_in(with: filter)
        self
      end

      # `groups` among the list's names, in order; `count` is the list's length (default: just `groups`).
      def has_listed_groups?(groups, count: groups.length)
        page.has_css?(LISTED_NAMES, count:, wait: 5) &&
          (all(LISTED_NAMES, wait: 5).map(&:text) & groups) == groups
      end

      def filter_by_badge(group_name)
        find(".admin-groups-list__row[data-item-id='#{group_name}'] .admin-groups-list__type").click
        self
      end
    end
  end
end
