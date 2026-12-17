# frozen_string_literal: true

# Spike: Explore suggestions, History and Favorites for the new admin navigation.
class Admin::FeaturesController < Admin::AdminController
  SUGGESTED_FEATURES = %i[chat_enabled solved_enabled discourse_reactions_enabled enable_badges]
  MIN_FAILED_SEARCHES = 2

  def explore
    suggestions = [setup_wizard, review_backlog, searches_without_results, *features_off].compact

    render json: { suggestions: }
  end

  def history
    visits = AdminPageVisit.where(user: current_user).order(:id).last(AdminPageVisit::MAX_PER_USER)
    render json: { visits: visits.map(&:as_page_json) }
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
    AdminFavoritePage
      .where(user: current_user)
      .order(:position, :id)
      .map { |page| page.as_page_json.except(:at) }
  end

  def setup_wizard
    { kind: "setup_wizard" } if Wizard.user_requires_completion?(current_user)
  end

  def review_backlog
    count = Reviewable.pending_count(current_user)
    { kind: "review_backlog", count: } if count > 0
  end

  def searches_without_results
    terms =
      SearchLog
        .where(created_at: 7.days.ago.., search_result_id: nil)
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
end
