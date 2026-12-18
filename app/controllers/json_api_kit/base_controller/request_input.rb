# frozen_string_literal: true

module JsonApiKit
  class BaseController
    module RequestInput
      extend ActiveSupport::Concern

      included do
        class_attribute :declared_actions, instance_accessor: false, default: {}.freeze

        rescue_from(ActiveRecord::RecordInvalid) do |error|
          render_validation_errors(error.record.errors)
        end
      end

      class_methods do
        def transition_action(name, *names)
          self.declared_actions =
            declared_actions.merge([name, *names].to_h { [it.to_s, :transition] }).freeze
        end
      end

      delegate :query, :body, to: :request_inputs, prefix: :request, private: true

      private

      def service_params = { params: request_body.parameters.merge(route_parameters), guardian: }

      def route_parameters = request.path_parameters.except(:controller, :action, :format)

      def render_document(value, **options)
        super(
          Document.from(value) { { resource: request_resource, input: request_query, client: } },
          **options,
        )
      end

      def render_validation_errors(errors)
        render_document(Document::Errors.new(*request_body.validation_errors(errors)))
      end

      def render_service_failure(result)
        Rails.logger.warn("JSON:API request failed\n#{result.inspect_steps}")
        render_document(Document::Errors.new(InternalServerError.new))
      end

      def request_inputs = @request_inputs ||= Request::Inputs.for(request_action)

      def request_action
        Request::Action.new(
          request:,
          resource: request_resource,
          kind: self.class.declared_actions[action_name],
        )
      end

      def request_resource = @request_resource ||= resource.new(guardian:, edition:)
    end
  end
end
