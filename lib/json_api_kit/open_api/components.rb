# frozen_string_literal: true

module JsonApiKit
  module OpenApi
    class Components
      Collision = Class.new(Error)

      attr_reader :edition

      def initialize(edition:)
        @edition = edition
        @surfaces = {}
        @schemas = Section.new("schemas")
        @parameters = Section.new("parameters")
        @headers = Section.new("headers")
        @responses = Section.new("responses")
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

      def schema(name, source:, &block) = schemas.register(name, source:, &block)

      def parameter(name, source:, &block) = parameters.register(name, source:, &block)

      def header(name, source:, &block) = headers.register(name, source:, &block)

      def response(name, source:, &block) = responses.register(name, source:, &block)

      def to_h = sections.to_h { [it.name, it.to_h.presence] }.compact

      private

      attr_reader :schemas, :parameters, :headers, :responses

      def sections = [schemas, parameters, headers, responses]
    end
  end
end
