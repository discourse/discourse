# frozen_string_literal: true

module DiscourseDataExplorer
  class RunQuery
    include Service::Base

    policy :can_run_queries

    params(from_resource: QueryRunResource) do
      include JsonApiKit::Request::Contract::RawAttributes

      attribute :params, QueryParamsType.new, default: -> { {} }
      attribute :limit, :integer, default: -> { SiteSetting.data_explorer_query_result_limit }
      attribute :explain, :boolean, default: false

      validates :query_id, presence: true
      validates :limit,
                numericality: {
                  only_integer: true,
                  greater_than_or_equal_to: 0,
                  less_than_or_equal_to: QUERY_RESULT_MAX_LIMIT,
                }
      validate { errors.add(:params, :invalid) if params.nil? }
      validate { errors.add(:explain, :invalid) if explain.nil? }
    end

    model :query
    policy :can_access_query
    policy :can_explain_query
    model :query_run, :execute_query
    policy :execution_succeeded, class_name: Policy::ExecutionSucceeded
    transaction { step :record_run }

    private

    def can_run_queries(guardian:)
      guardian.authenticated?
    end

    def fetch_query(params:)
      Query.visible.find_by(id: params.query_id)
    end

    def can_access_query(guardian:, query:)
      guardian.user_can_access_query?(query)
    end

    def can_explain_query(guardian:, params:)
      !params.explain || guardian.is_admin?
    end

    def execute_query(query:, params:, guardian:)
      QueryRun.new(
        id: SecureRandom.uuid,
        query_id: query.id,
        limit: params.limit,
        explain: params.explain,
        result:
          QueryRunner.run(
            query,
            params.params,
            current_user: guardian.user,
            explain: params.explain,
            limit: params.limit,
          ),
      )
    end

    def record_run(query:)
      query.update_columns(last_run_at: Time.current)
      QueryStat.log(query.id)
      QueryVersion.record_run(query.id)
    end
  end
end
