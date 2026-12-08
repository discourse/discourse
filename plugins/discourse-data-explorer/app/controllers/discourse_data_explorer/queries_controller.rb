# frozen_string_literal: true

module DiscourseDataExplorer
  class QueriesController < JsonApiKit::BaseController
    requires_plugin PLUGIN_NAME

    before_action :ensure_admin

    resource :queries
    transition_action :restore

    def create
      CreateQuery.call(service_params) do |result|
        on_success { |query:| render_document(query, status: :created) }
        on_failed_policy(:can_create_query) { raise Discourse::InvalidAccess }
        on_failed_contract { |contract| render_validation_errors(contract.errors) }
        on_failed_policy(:requested_groups_exist) { raise Discourse::NotFound }
        on_model_errors(:query) { |query| render_validation_errors(query.errors) }
        on_exceptions(ActiveRecord::RecordInvalid) do |error|
          render_validation_errors(error.record.errors)
        end
        on_failure { render_service_failure(result) }
      end
    end

    def update
      UpdateQuery.call(service_params) do |result|
        on_success { |query:| render_document(query) }
        on_failed_policy(:can_update_query) { raise Discourse::InvalidAccess }
        on_model_not_found(:query) { raise Discourse::NotFound }
        on_failed_contract { |contract| render_validation_errors(contract.errors) }
        on_failed_policy(:requested_groups_exist) { raise Discourse::NotFound }
        on_exceptions(ActiveRecord::RecordInvalid) do |error|
          render_validation_errors(error.record.errors)
        end
        on_failure { render_service_failure(result) }
      end
    end

    def destroy
      DestroyQuery.call(service_params) do |result|
        on_success { head :no_content }
        on_failed_policy(:can_destroy_query) { raise Discourse::InvalidAccess }
        on_model_not_found(:query) { raise Discourse::NotFound }
        on_failure { render_service_failure(result) }
      end
    end

    def restore
      RestoreQuery.call(service_params) do |result|
        on_success { |query:| render_document(query) }
        on_failed_policy(:can_restore_query) { raise Discourse::InvalidAccess }
        on_model_not_found(:query) { raise Discourse::NotFound }
        on_failure { render_service_failure(result) }
      end
    end
  end
end
