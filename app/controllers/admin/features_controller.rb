# frozen_string_literal: true

# Spike: rule-based suggestions for the Explore tiles on the new admin Home.
class Admin::FeaturesController < Admin::AdminController
  SUGGESTED_FEATURES = %i[chat_enabled solved_enabled discourse_reactions_enabled enable_badges]
  MIN_FAILED_SEARCHES = 2

  def explore
    suggestions = [setup_wizard, review_backlog, searches_without_results, *features_off].compact

    render json: { suggestions: }
  end

  private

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
