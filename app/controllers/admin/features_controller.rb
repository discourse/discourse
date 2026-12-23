# frozen_string_literal: true

class Admin::FeaturesController < Admin::StaffController
  # Which of these feature switches lack something they can't be turned on
  # without, whether they're on or not, and why: their setting's own validation (a validator or a
  # `validate_<name>` check) refuses `true`, e.g. a login provider without
  # its credentials. Checking Discourse ID's would register the site with it, so
  # that one is only checked when it's turned on.
  CHECKED_ON_ENABLE = %i[enable_discourse_id].freeze

  def setup
    names =
      Array(params[:settings]).map(&:to_s).select { SiteSetting.has_setting?(_1) }.map(&:to_sym) -
        CHECKED_ON_ENABLE
    needs_setup =
      names.filter_map do |name|
        next if SiteSetting.type_supervisor.get_type(name) != :bool
        SiteSetting.type_supervisor.to_db_value(name, true)
        nil
      rescue Discourse::InvalidParameters => e
        [name, e.message.delete_prefix("#{name}: ")]
      end

    render json: { needs_setup: needs_setup.to_h }
  end
end
