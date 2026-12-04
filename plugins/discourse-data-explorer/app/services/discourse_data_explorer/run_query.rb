# frozen_string_literal: true

module DiscourseDataExplorer
  class RunQuery
    include Service::Base

    policy :can_run_queries

    params(from_resource: QueryRunResource) do
      include JsonApiKit::Request::Contract::RawAttributes

      attribute :params, :hash, default: -> { {} }
      attribute :limit, :integer, default: -> { SiteSetting.data_explorer_query_result_limit }
      attribute :explain, :boolean, default: false

      validates :query_id, presence: true
      validates :limit,
                numericality: {
                  only_integer: true,
                  greater_than_or_equal_to: 0,
                  less_than_or_equal_to: QUERY_RESULT_MAX_LIMIT,
                }
      validate :validate_query_params
      validate { errors.add(:explain, :invalid) if provided?(:explain) && explain.nil? }

      def query_params
        return {} unless params

        params.each_with_object({}) do |(key, value), normalized|
          normalized[key.to_s] = normalize_param_value(value)
        end
      end

      private

      def validate_query_params
        if (provided?(:params) && params.nil?) || params&.values&.any? { !valid_param_value?(it) }
          errors.add(:params, :invalid)
        end
      end

      def valid_param_value?(value)
        scalar_param_value?(value) || (value.is_a?(Array) && value.all? { scalar_param_value?(it) })
      end

      def scalar_param_value?(value)
        !value.is_a?(Hash) && !value.is_a?(Array)
      end

      def normalize_param_value(value)
        case value
        when nil
          nil
        when Array
          value.map { it.nil? ? "#null" : it.to_s }.join(",")
        else
          value.to_s
        end
      end
    end

    model :query
    policy :can_access_query
    policy :can_explain_query
    step :execute_query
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
      result =
        QueryRunner.run(
          query,
          params.query_params,
          current_user: guardian.user,
          explain: params.explain,
          limit: params.limit,
        )
      if (error = result[:error])
        message =
          if error.is_a?(ValidationError)
            error.message
          elsif guardian.is_admin?
            QueryErrorFormatter.message(error)
          else
            I18n.t("discourse_data_explorer.errors.query_execution_failed")
          end
        fail!(message)
      end

      context[:query_run] = QueryRun.new(
        id: SecureRandom.uuid,
        query_id: query.id,
        limit: params.limit,
        explain: params.explain,
        result:,
      )
    end

    def record_run(query:)
      query.update_columns(last_run_at: Time.current)
      QueryStat.log(query.id)
    end
  end
end
