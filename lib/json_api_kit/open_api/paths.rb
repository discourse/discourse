# frozen_string_literal: true

module JsonApiKit
  module OpenApi
    class Paths
      def initialize(endpoints, components:, version:)
        @endpoints = endpoints
        @components = components
        @version = version
      end

      def to_h
        path_items.to_h { [it.template, it.to_h] }
      end

      private

      attr_reader :endpoints, :components, :version

      def path_items
        operations.group_by(&:path_shape).values.map { PathItem.new(it) }.sort_by(&:template)
      end

      def operations
        endpoints.map { Operation.new(it, components:, version:) }
      end
    end
  end
end
