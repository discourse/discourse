# frozen_string_literal: true

module DiscourseDataExplorer
  class RestoreQuery
    include Service::Base

    policy :can_restore_query

    transaction do
      model :query
      step :restore_query
    end

    private

    def can_restore_query(guardian:)
      guardian.is_admin?
    end

    def fetch_query(params:)
      Query.lock.find_by(id: params.id)
    end

    def restore_query(query:)
      query.update!(hidden: false)
    end
  end
end
