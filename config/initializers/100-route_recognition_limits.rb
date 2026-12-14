# frozen_string_literal: true

require "discourse/route_recognition_limits"

ActionDispatch::Routing::RouteSet.prepend(Discourse::RouteRecognitionLimits::RouteSetExtension)
