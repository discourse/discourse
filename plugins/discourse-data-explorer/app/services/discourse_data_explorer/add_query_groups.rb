# frozen_string_literal: true

module DiscourseDataExplorer
  class AddQueryGroups
    include Service::Base

    policy :can_add_query_groups
    model :query

    params(from_resource: QueryResource, only: %i[group_ids]) do
      validates :group_ids, presence: true

      def requested_group_ids = Array.wrap(group_ids).uniq
    end

    model :groups, optional: true
    policy :requested_groups_exist

    transaction do
      model :query, :lock_query
      step :grant_group_access
    end

    private

    def can_add_query_groups(guardian:)
      guardian.is_admin?
    end

    def fetch_query(params:)
      Query.visible.find_by(id: params.id)
    end

    def fetch_groups(params:)
      Group.where(id: params.requested_group_ids).to_a
    end

    def requested_groups_exist(params:, groups:)
      groups.size == params.requested_group_ids.size
    end

    def lock_query(query:)
      Query.visible.lock.find_by(id: query.id)
    end

    def grant_group_access(query:, groups:)
      query.query_groups.insert_all(
        groups.map { { group_id: it.id } },
        unique_by: %i[query_id group_id],
      )
    end
  end
end
