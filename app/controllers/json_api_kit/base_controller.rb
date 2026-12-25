# frozen_string_literal: true

module JsonApiKit
  class BaseController < EndpointController
    include Fetching
    include RequestInput

    class_attribute :declared_operations, instance_accessor: false, default: {}.freeze

    class << self
      def transition_action(name, *names)
        self.declared_operations =
          declared_operations.merge([name, *names].to_h { [it.to_s, Operation::Transition] }).freeze
      end

      def operation_for(action_name, http_method:)
        Action.new(self, name: action_name, http_method:).operation
      end
    end
  end
end
