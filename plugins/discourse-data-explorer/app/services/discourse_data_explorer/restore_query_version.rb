# frozen_string_literal: true

module DiscourseDataExplorer
  class RestoreQueryVersion
    include Service::Base

    policy :can_restore_query_version

    params do
      attribute :query_id, :integer
      attribute :version_number, :integer

      validates :query_id, :version_number, presence: true
    end

    transaction do
      model :query
      model :version
      step :restore_version
    end

    only_if(:sql_changed?) { step :invalidate_cached_results }

    private

    def can_restore_query_version(guardian:)
      guardian.is_admin?
    end

    def fetch_query(params:)
      Query.visible.lock.find_by(id: params.query_id)
    end

    def fetch_version(query:, params:)
      query.versions.find_by(version_number: params.version_number)
    end

    def restore_version(query:, version:, guardian:)
      query.restore_version!(version, user: guardian.user)
    end

    def sql_changed?(query:)
      query.saved_change_to_sql?
    end

    def invalidate_cached_results(query:)
      ActiveRecord.after_all_transactions_commit { QueryRunner.invalidate(query.id) }
    end
  end
end
