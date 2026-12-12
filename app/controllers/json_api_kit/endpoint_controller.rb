# frozen_string_literal: true

module JsonApiKit
  class EndpointController < ::ApplicationController
    UnsupportedRoute = Class.new(StandardError)

    skip_before_action :check_xhr, :redirect_to_login_if_required, raise: false
    wrap_parameters false

    # Order matters here
    include Rendering
    include Negotiating
    include Versioning
    include Serving
    include ClientContext

    class << self
      def endpoints_for(**) = Endpoints::Resolution.new(controller: self, **).endpoints

      def operation_for(_action_name, http_method:)
        raise UnsupportedRoute, "#{self} must implement .operation_for."
      end
    end

    private

    # Run before Instrumentation#process_action reads filtered_parameters ahead
    # of before_action callbacks. The Kit reads raw_post when an action accepts
    # a body.
    def process_action(*)
      request.request_parameters = {}.with_indifferent_access
      super
    end
  end
end
