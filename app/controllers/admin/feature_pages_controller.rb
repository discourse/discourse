# frozen_string_literal: true

class Admin::FeaturePagesController < Admin::StaffController
  before_action :ensure_new_navigation

  # The plugin features and tab settings the new admin navigation reads
  # (AdminFeatureData), loaded once per admin session rather than preloaded on
  # every page.
  def registry
    render json: AdminFeatureData.as_json
  end

  private

  def ensure_new_navigation
    if !UpcomingChanges.enabled_for_user?(:admin_new_navigation, current_user)
      raise Discourse::NotFound
    end
  end
end
