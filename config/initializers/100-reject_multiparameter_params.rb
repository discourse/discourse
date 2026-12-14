# frozen_string_literal: true

require "discourse/reject_multiparameter_params"

ActiveSupport.on_load(:action_controller_base) do
  include Discourse::RejectMultiparameterParams::Controller
end
