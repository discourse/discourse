# frozen_string_literal: true

# Spike: what Explore lists, and which features can't be switched on yet.
class Admin::FeaturesController < Admin::StaffController
  # Only admins can switch features on or set them up.
  def explore
    render json: { features: current_user.admin? ? AdminUnusedFeatures.this_week : [] }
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
end
