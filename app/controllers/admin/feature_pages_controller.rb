# frozen_string_literal: true

class Admin::FeaturePagesController < Admin::StaffController
  SUGGESTED_FEATURES = %i[chat_enabled solved_enabled discourse_reactions_enabled enable_badges]
  MIN_FAILED_SEARCHES = 2

  # Before the HTML check that serves the app shell, so pages are not found too.
  prepend_before_action :ensure_new_navigation

  # Pages of the new admin navigation, rendered by the client.
  def index
    render body: nil
  end

  # The admin navigation's map, resolved for the user, and tab settings
  # (AdminFeatureData), for an admin session whose first page didn't carry
  # them (AdminNavigationPreload).
  def registry
    render json: AdminFeatureData.as_json(guardian)
  end

  # Which of these feature switches can't be turned on yet, and why: their
  # setting's own validation refuses `true`, e.g. a login provider without
  # its credentials.
  def setup
    names =
      Array(params[:settings]).map(&:to_s).select { SiteSetting.has_setting?(_1) }.map(&:to_sym)
    needs_setup =
      names.filter_map do |name|
        next if SiteSetting.type_supervisor.get_type(name) != :bool || SiteSetting.get(name)
        SiteSetting.type_supervisor.to_db_value(name, true)
        nil
      rescue Discourse::InvalidParameters => e
        [name, e.message.delete_prefix("#{name}: ")]
      end

    render json: { needs_setup: needs_setup.to_h }
  end

  # Home's Explore suggestions. Moderators get only what they can act on:
  # searches without results (they can read the search logs).
  def explore
    suggestions =
      if current_user.admin?
        [setup_wizard, searches_without_results, *features_off]
      else
        [searches_without_results]
      end

    render json: { suggestions: suggestions.compact }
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
    if !pages.exists?(url: params[:url])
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

  def setup_wizard
    { kind: "setup_wizard" } if Wizard.user_requires_completion?(current_user)
  end

  def searches_without_results
    terms =
      SearchLog
        .where(created_at: 7.days.ago.., search_result_id: nil)
        .where("user_id IS NULL OR user_id <> ?", current_user.id)
        .group(:term)
        .having("COUNT(*) >= ?", MIN_FAILED_SEARCHES)
        .order("COUNT(*) DESC")
        .limit(3)
        .pluck(:term)
    { kind: "searches_without_results", terms: } if terms.present?
  end

  def features_off
    SUGGESTED_FEATURES
      .select { |name| SiteSetting.has_setting?(name) && SiteSetting.get(name) == false }
      .first(2)
      .map { |setting| { kind: "feature_off", setting: } }
  end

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
    return pages if current_user.admin?
    pages.select { |page| routable?(page.url) }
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

  def ensure_new_navigation
    if !UpcomingChanges.enabled_for_user?(:admin_new_navigation, current_user)
      # Without these pages the path falls through to permalinks, as before.
      raise Discourse::NotFound.new(check_permalinks: true)
    end
  end
end
