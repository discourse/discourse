# frozen_string_literal: true

module DiscourseDataExplorer
  class QueryGroupBookmarkable < BaseBookmarkable
    def self.model
      QueryGroup
    end

    def self.serializer
      QueryGroupBookmarkSerializer
    end

    def self.preload_associations
      %i[data_explorer_queries groups]
    end

    def self.list_query(user, guardian)
      admin = user.admin?
      group_ids = []
      if !admin
        group_ids = user.visible_groups.pluck(:id)
        return if group_ids.empty?
      end

      query =
        user
          .bookmarks_of_type("DiscourseDataExplorer::QueryGroup")
          .joins(
            "INNER JOIN data_explorer_query_groups ON data_explorer_query_groups.id = bookmarks.bookmarkable_id",
          )
          .joins(
            "LEFT JOIN data_explorer_queries ON data_explorer_queries.id = data_explorer_query_groups.query_id",
          )
      if !admin
        query = query.where("data_explorer_query_groups.group_id IN (?)", group_ids)
        query = query.where("data_explorer_queries.hidden = false")
      end
      query
    end

    # Searchable only by data_explorer_queries name
    def self.search_query(bookmarks, query, ts_query, &bookmarkable_search)
      bookmarkable_search.call(
        bookmarks,
        ActiveRecord::Base.sanitize_sql_array(["data_explorer_queries.name ILIKE ?", query]),
      )
    end

    def self.validate_before_create(guardian, bookmarkable)
      if bookmarkable.blank? || !can_see_bookmarkable?(guardian, bookmarkable)
        raise Discourse::InvalidAccess
      end
    end

    def self.reminder_handler(bookmark)
      send_reminder_notification(
        bookmark,
        data: {
          title: bookmark.bookmarkable.query.name,
          bookmarkable_url:
            "/g/#{bookmark.bookmarkable.group.name}/reports/#{bookmark.bookmarkable.query.id}",
        },
      )
    end

    def self.reminder_conditions(bookmark)
      bookmark.bookmarkable.present? && can_see?(bookmark.user.guardian, bookmark)
    end

    def self.can_see?(guardian, bookmark)
      can_see_bookmarkable?(guardian, bookmark.bookmarkable)
    end

    def self.can_see_bookmarkable?(guardian, bookmarkable)
      return false if bookmarkable.blank? || bookmarkable.group.blank? || bookmarkable.query.blank?
      return true if guardian.is_admin?

      !bookmarkable.query.hidden? &&
        guardian.group_and_user_can_access_query?(bookmarkable.group, bookmarkable.query)
    end

    def self.visible_scope(guardian)
      query_groups = QueryGroup.joins(:query, :group)
      return query_groups if guardian.is_admin?

      query_groups.where(
        data_explorer_queries: {
          hidden: false,
        },
        group_id: GroupUser.where(user_id: guardian.user&.id).select(:group_id),
      )
    end
  end
end
