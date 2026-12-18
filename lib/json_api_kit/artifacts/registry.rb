# frozen_string_literal: true

module JsonApiKit
  module Artifacts
    class Registry
      DuplicateGenerator = Class.new(Error)

      def initialize
        @factories = {}
      end

      def register(name, &factory)
        key = name.to_sym
        if factories.key?(key)
          raise DuplicateGenerator, "Artifact generator :#{key} is already registered."
        end

        factories[key] = factory
      end

      def plan
        Plan.new.tap { |plan| factories.each { |name, factory| plan.add(name, factory.call) } }
      end

      private

      attr_reader :factories
    end
  end
end
