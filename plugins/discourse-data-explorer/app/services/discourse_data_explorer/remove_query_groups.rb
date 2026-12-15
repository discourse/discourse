# frozen_string_literal: true

module DiscourseDataExplorer
  class RemoveQueryGroups
    include Service::Base

    policy :can_remove_query_groups
    model :query

    params(from_resource: QueryResource, only: %i[group_ids]) do
      validates :group_ids, presence: true
    end

    transaction do
      model :query, :lock_query
      step :revoke_group_access
    end

    private

    def can_remove_query_groups(guardian:)
      guardian.is_admin?
    end

    def fetch_query(params:)
      Query.visible.find_by(id: params.id)
    end

    def lock_query(query:)
      Query.visible.lock.find_by(id: query.id)
    end

    def revoke_group_access(query:, params:)
      query.query_groups.where(group_id: params.group_ids).delete_all
    end
  end
end
