# frozen_string_literal: true

# Rails `ActionController::Parameters#permitted_scalar_filter` scans every key
# on each `permit` call to also allow legacy multiparameter attributes such as
# `field(1)`, `field(1i)`, and `field(1f)` (used by Rails `date_select` helpers).
# Discourse does not use Rails multiparameter form helpers and Rails offers no
# configuration flag to disable them, so we override `permitted_scalar_filter`
# to only permit exact scalar keys.
module DisableMultiparameterParameters
  private

  def permitted_scalar_filter(params, permitted_key)
    permitted_key = permitted_key.to_s

    if has_key?(permitted_key) && permitted_scalar?(self[permitted_key])
      params[permitted_key] = self[permitted_key]
    end
  end
end

ActionController::Parameters.prepend(DisableMultiparameterParameters)
