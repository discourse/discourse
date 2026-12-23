# frozen_string_literal: true

module JsonApiKit
  module OpenApi
    class PathItem
      METHOD_ORDER = %w[get post patch delete].freeze
      private_constant :METHOD_ORDER

      attr_reader :template

      def initialize(operations)
        @operations = operations
        @template = operations.first.path_template
        verify_templates!
        verify_unique_methods!
      end

      def to_h
        operations
          .sort_by { METHOD_ORDER.index(it.method_key) || METHOD_ORDER.size }
          .to_h { [it.method_key, it.to_h] }
      end

      private

      attr_reader :operations

      def verify_templates!
        return unless conflict

        raise Document::Collision,
              "conflicting path templates for the same shape: " \
                "#{operations.first.source} and #{conflict.source}."
      end

      def conflict = @conflict ||= operations.find { it.path_template != template }

      def verify_unique_methods!
        operations
          .group_by(&:method_key)
          .each do |method_key, (original, duplicate)|
            next unless duplicate

            raise Document::Collision,
                  "duplicate endpoint for #{method_key.upcase} #{template}: " \
                    "#{original.source} and #{duplicate.source}."
          end
      end
    end
  end
end
