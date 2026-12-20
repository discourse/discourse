# frozen_string_literal: true

# Spike: an admin page's first load carries the admin navigation
# (AdminFeatureData), so the sidebar and the page render without waiting for
# GET /admin/features/registry.json. Other pages leave it out; the admin
# client loads it when it first needs it. Stored as the layout preloader
# starts, since check_xhr renders an HTML load before the action's own
# callbacks run.
module AdminNavigationPreload
  private

  def initialize_application_layout_preloader
    super
    return if !guardian.is_staff? || !request.get? || request.xhr? || request.format&.json?
    AdminFeatureData
      .as_json(guardian)
      .each { |key, value| store_preloaded(key, MultiJson.dump(value)) }
  end
end
