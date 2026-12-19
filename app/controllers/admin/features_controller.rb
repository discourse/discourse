# frozen_string_literal: true

# Spike: Explore suggestions for Home. Moderators get only what they can act
# on: searches without results (they can read the search logs).
class Admin::FeaturesController < Admin::StaffController
  SUGGESTED_FEATURES = %i[chat_enabled solved_enabled discourse_reactions_enabled enable_badges]
  MIN_FAILED_SEARCHES = 2

  def explore
    return render json: { suggestions: [searches_without_results].compact } if !current_user.admin?

    suggestions = [setup_wizard, searches_without_results, *features_off].compact
    version = DiscourseUpdates.check_version.as_json

    render json: { suggestions:, version: }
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
end
