# frozen_string_literal: true

# A feature's Overview tab in the new admin navigation (AdminFeatureSummaries).
class Admin::FeatureSummariesController < Admin::StaffController
  prepend_before_action :ensure_new_navigation

  def show
    summary = AdminFeatureSummaries.for(params[:feature_id], guardian)
    raise Discourse::NotFound if !summary

    render json: summary.as_json
  end

  private

  def ensure_new_navigation
    if !UpcomingChanges.enabled_for_user?(:admin_new_navigation, current_user)
      # Without this endpoint the path falls through to permalinks, as before.
      raise Discourse::NotFound.new(check_permalinks: true)
    end
  end
end
