# frozen_string_literal: true

module DiscourseDataExplorer
  class QueryRunsController < JsonApiKit::BaseController
    requires_plugin PLUGIN_NAME

    resource :query_runs

    def create
      RunQuery.call(service_params) do |result|
        on_success { |query_run:| render_document(query_run, status: :created) }
        on_failed_policy(:can_run_queries) { raise Discourse::InvalidAccess }
        on_failed_contract { |contract| render_validation_errors(contract.errors) }
        on_model_not_found(:query) { raise Discourse::NotFound }
        on_failed_policy(:can_access_query) { raise Discourse::NotFound }
        on_failed_policy(:can_explain_query) { raise Discourse::InvalidAccess }
        on_failed_step(:execute_query) { |step| raise QueryRun::ExecutionError.new(step.error) }
        on_failure { render_service_failure(result) }
      end
    end
  end
end
