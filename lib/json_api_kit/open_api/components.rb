# frozen_string_literal: true

module JsonApiKit
  module OpenApi
    class Components
      Collision = Class.new(Error)

      SECTIONS = %w[schemas parameters headers responses].freeze
      KEY_PATTERN = /\A[A-Za-z0-9._-]+\z/
      private_constant :SECTIONS, :KEY_PATTERN

      attr_reader :edition

      def initialize(edition:)
        @edition = edition
        @surfaces = {}
        @entries = SECTIONS.to_h { [it, {}] }
        @sources = SECTIONS.to_h { [it, {}] }
      end

      def surface_for(resource)
        @surfaces[resource] ||= Resource::Surface.new(resource, edition:)
      end

      def schema_for(resource, role, &block)
        schema(
          "#{surface_for(resource).type.upcase_first}#{role}",
          source: [resource, role],
          &block
        )
      end

      def schema(name, source:, &block) = register("schemas", name, source:, &block)

      def parameter(name, source:, &block) = register("parameters", name, source:, &block)

      def header(name, source:, &block) = register("headers", name, source:, &block)

      def response(name, source:, &block) = register("responses", name, source:, &block)

      def to_h
        SECTIONS.each_with_object({}) do |section, result|
          next if entries.fetch(section).empty?
          result[section] = entries.fetch(section).sort.to_h
        end
      end

      private

      attr_reader :entries, :sources

      def register(section, name, source:)
        unless KEY_PATTERN.match?(name)
          raise ArgumentError, "invalid OpenAPI component name #{name.inspect}."
        end

        section_sources = sources.fetch(section)
        if section_sources.key?(name)
          existing_source = section_sources.fetch(name)
          return ref(section, name) if existing_source == source

          raise Collision,
                "duplicate OpenAPI component #{section}/#{name}: " \
                  "#{existing_source} conflicts with #{source}."
        end

        build_entry(section, name, source:) { yield }
        ref(section, name)
      end

      def build_entry(section, name, source:)
        sources.fetch(section)[name] = source
        entries.fetch(section)[name] = yield
      rescue StandardError
        sources.fetch(section).delete(name)
        raise
      end

      def ref(section, name) = { "$ref" => "#/components/#{section}/#{name}" }
    end
  end
end
