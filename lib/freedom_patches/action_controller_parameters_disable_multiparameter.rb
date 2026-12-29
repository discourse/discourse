# frozen_string_literal: true

# Rails `ActionController::Parameters#permitted_scalar_filter` scans every key
# on each `permit` call so permitting a single scalar attribute (such as `:foo`)
# also permits an unbounded number of multiparameter keys (`foo(1)`, `foo(1i)`,
# `foo(1f)`, etc.) used by Rails helpers like `date_select`.
#
# Discourse does not use Rails multiparameter form helpers. Leaving this enabled
# lets callers of `permit(:foo)` unexpectedly receive arbitrary numbers of
# `foo(Ni)` keys when they expect at most one scalar key, and adds a full key
# scan on every `permit` call. Rails offers no configuration option to disable
# this behavior, so we override `permitted_scalar_filter` to only permit exact
# scalar keys.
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
