# frozen_string_literal: true

class Admin::FeaturePagesController < Admin::StaffController
  # Before the HTML check that serves the app shell, so pages are not found too.
  prepend_before_action :ensure_new_navigation

  # Pages of the new admin navigation, rendered by the client.
  def index
    render body: nil
  end

  # The plugin features and tab settings the new admin navigation reads
  # (AdminFeatureData), loaded once per admin session rather than preloaded on
  # every page.
  def registry
    render json: AdminFeatureData.as_json
  end

  private

  def ensure_new_navigation
    if !UpcomingChanges.enabled_for_user?(:admin_new_navigation, current_user)
      # Without these pages the path falls through to permalinks, as before.
      raise Discourse::NotFound.new(check_permalinks: true)
    end
  end
end
