# frozen_string_literal: true

module Service
  module Base
    # @!visibility private
    class TransactionStep < Step
      include StepsHelpers

      attr_reader :steps

      def initialize(requires_new:, &block)
        super("")
        @requires_new = requires_new
        @steps = []
        instance_exec(&block)
      end

      def run_step
        ActiveRecord::Base.transaction(requires_new: @requires_new) do
          steps.each { |step| step.call(instance, context) }
        end
      end
    end
  end
end
