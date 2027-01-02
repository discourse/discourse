# frozen_string_literal: true

module JsonApiKit
  class BaseController
    class Action
      FETCHING_OPERATIONS = {
        "index" => Operation::Collection,
        "show" => Operation::Individual,
      }.freeze
      private_constant :FETCHING_OPERATIONS

      HTTP_OPERATIONS = {
        HttpMethod::POST => Operation::Create,
        HttpMethod::PATCH => Operation::Update,
        HttpMethod::DELETE => Operation::Delete,
      }.freeze
      private_constant :HTTP_OPERATIONS

      def initialize(controller, name:, http_method:)
        @controller = controller
        @name = name.to_s
        @http_method = HttpMethod.for(http_method)
      end

      def operation
        operation_class&.new(resource: declared_resource) or
          raise EndpointController::UnsupportedRoute, "custom index actions are not supported."
      end

      def inputs(request, resource:)
        (operation_class || Operation::Individual).new(resource: declared_resource).inputs(
          request,
          resource:,
        )
      end

      private

      attr_reader :controller, :name, :http_method

      delegate :declared_operations, :declared_resource, to: :controller, private: true

      def operation_class
        declared_operations.fetch(name) { fetching_operation || custom_operation }
      end

      def fetching_operation = (FETCHING_OPERATIONS[name] if built_in_fetching?)

      def custom_operation
        HTTP_OPERATIONS.fetch(http_method) { Operation::Individual unless name == "index" }
      end

      def built_in_fetching?
        controller.public_method_defined?(name) &&
          controller.instance_method(name).owner == Fetching
      end
    end
  end
end
