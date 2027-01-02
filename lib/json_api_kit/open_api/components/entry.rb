# frozen_string_literal: true

module JsonApiKit
  module OpenApi
    class Components
      class Entry
        KEY_PATTERN = /\A[A-Za-z0-9._-]+\z/
        private_constant :KEY_PATTERN

        attr_reader :key, :value

        def initialize(section, key, source:)
          unless KEY_PATTERN.match?(key)
            raise ArgumentError, "invalid OpenAPI component name #{key.inspect}."
          end

          @section = section
          @key = key.dup.freeze
          @source = source
        end

        def build
          @value = yield
          ref
        end

        def complete? = instance_variable_defined?(:@value)

        def ref_for(candidate)
          unless source == candidate
            raise Collision,
                  "duplicate OpenAPI component #{path}: #{source} conflicts with #{candidate}."
          end

          ref
        end

        private

        attr_reader :section, :source

        def path = "#{section}/#{key}"

        def ref = { "$ref" => "#/components/#{path}" }
      end
    end
  end
end
