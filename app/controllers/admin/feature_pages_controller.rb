# frozen_string_literal: true

# Spike: History and Favorites for the new admin navigation, for all staff.
# Moderators only get back pages the server would serve them.
class Admin::FeaturePagesController < Admin::StaffController
  # The plugin features and tab settings the navigation reads (AdminFeatureData).
  def registry
    render json: AdminFeatureData.as_json(guardian)
  end

  def history
    visits = AdminPageVisit.where(user: current_user).order(:id).last(AdminPageVisit::MAX_PER_USER)
    render json: { visits: reachable(visits).map(&:as_page_json) }
  end

  def record_visit
    AdminPageVisit.record!(current_user, page_params)
    render json: success_json
  end

  def clear_history
    AdminPageVisit.where(user: current_user).delete_all
    render json: success_json
  end

  def favorites
    AdminFavoritePage.seed!(current_user)
    render json: { pages: favorite_pages }
  end

  def add_favorite
    pages = AdminFavoritePage.where(user: current_user)
    unless pages.exists?(url: params[:url])
      pages.create!(position: pages.maximum(:position).to_i + 1, **page_params)
    end
    render json: { pages: favorite_pages }
  end

  def remove_favorite
    AdminFavoritePage.where(user: current_user, url: params.require(:url)).delete_all
    render json: { pages: favorite_pages }
  end

  def reorder_favorites
    AdminFavoritePage.reorder!(current_user, Array(params.require(:urls)))
    render json: { pages: favorite_pages }
  end

  private

  def page_params
    params.permit(:url, :title, :icon).to_h.symbolize_keys
  end

  def favorite_pages
    pages = AdminFavoritePage.where(user: current_user).order(:position, :id)
    reachable(pages).map { |page| page.as_page_json.except(:at) }
  end

  # Pages saved while the user was an admin can be admin-only; the routes'
  # own constraints say whether the user can open them now.
  def reachable(pages)
    pages = pages.reject { |page| plugin_off?(page.url) }
    return pages if current_user.admin?
    pages.select { |page| routable?(page.url) }
  end

  # A plugin that's off has no pages but its settings; the others are back once
  # it's on.
  def plugin_off?(url)
    id = url[%r{\A/admin/plugins/([^/?#]+)/(?!settings\b)}, 1]
    plugin = id && (Discourse.plugins_by_name[id] || Discourse.plugins_by_name["discourse-#{id}"])
    plugin.present? && !plugin.enabled?
  end

  def routable?(url)
    path = url.split(/[?#]/, 2).first
    env =
      Rack::MockRequest.env_for(
        path,
        "HTTP_ACCEPT" => "text/html",
        Auth::DefaultCurrentUserProvider::CURRENT_USER_KEY => current_user,
      )
    Rails.application.routes.recognize_path_with_request(ActionDispatch::Request.new(env), path, {})
    true
  rescue ActionController::RoutingError
    false
  end
end
