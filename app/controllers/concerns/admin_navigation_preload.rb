# frozen_string_literal: true

# With the new admin navigation on, an admin page's first load carries the
# navigation's data (AdminFeatureData, resolved for the user), so the sidebar
# paints without fetching GET /admin/features/registry.json. Stored as the
# layout preloader starts, since check_xhr renders an HTML load before the
# controller's own callbacks run.
module AdminNavigationPreload
  private

  def initialize_application_layout_preloader
    super
    return if !request.get? || request.xhr? || request.format&.json?
    return if !guardian.is_staff?
    return if !UpcomingChanges.enabled_for_user?(:admin_new_navigation, current_user)

    AdminFeatureData
      .as_json(guardian)
      .each { |key, value| store_preloaded(key, MultiJson.dump(value)) }
  end
end
