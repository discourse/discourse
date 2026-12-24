# frozen_string_literal: true

module DiscourseDataExplorer
  class QueryVersionsController < ApplicationController
    requires_plugin PLUGIN_NAME

    before_action :ensure_admin

    def index
      query = Query.visible.find_by(id: params[:query_id])
      raise Discourse::NotFound if query.blank?

      versions = query.versions.includes(:user).order(version_number: :desc)
      render_json_dump(
        query: query.slice(:id, :name),
        versions: serialize_data(versions, QueryVersionSerializer),
      )
    end

    def restore
      RestoreQueryVersion.call(service_params) do
        on_success { |query:| render_serialized(query, QueryDetailsSerializer, root: "query") }
        on_failed_policy(:can_restore_query_version) { raise Discourse::InvalidAccess }
        on_failed_contract { |contract| render_json_error(contract, type: :record_invalid) }
        on_model_not_found(:query) { raise Discourse::NotFound }
        on_model_not_found(:version) { raise Discourse::NotFound }
        on_failure { render(json: failed_json, status: :unprocessable_entity) }
      end
    end
  end
end
