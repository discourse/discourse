# frozen_string_literal: true

# Spike: Explore's suggestions, and which of them this staff member has seen
# enough of. Only admins can set up the site or switch features on.
class Admin::FeaturesController < Admin::StaffController
  MAX_SEEN = 50

  def explore
    render json: {
             suggestions: current_user.admin? ? [setup_wizard, *features].compact : [],
             rotated_out:
               AdminExploreImpression.where(user: current_user).rotated_out.pluck(:suggestion),
           }
  end

  def explore_seen
    suggestions = Array(params.require(:suggestions)).first(MAX_SEEN).map { _1.to_s.first(100) }
    AdminExploreImpression.seen!(current_user, suggestions)
    render json: success_json
  end

  def explore_clicked
    AdminExploreImpression.clicked!(current_user, params.require(:suggestion).to_s)
    render json: success_json
  end

  # Which of these feature switches can't be turned
  # on yet, and why: their setting's own validation (a validator or a
  # `validate_<name>` check) refuses `true`, e.g. a login provider without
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

  private

  def setup_wizard
    { kind: "setup_wizard" } if Wizard.user_requires_completion?(current_user)
  end

  def features
    AdminFeatureSuggestions.all.map { { kind: "feature", **_1 } }
  end
end
