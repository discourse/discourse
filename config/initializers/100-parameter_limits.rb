# frozen_string_literal: true

require "rack/query_parser"
require "discourse/parameter_limits"

max_param_depth = Discourse::ParameterLimits.default_max_depth
Rack::Utils.param_depth_limit = max_param_depth
ActionDispatch::ParamBuilder.default = ActionDispatch::ParamBuilder.make_default(max_param_depth)
ActionDispatch::Request.prepend(Discourse::ParameterLimits::RequestExtension)
