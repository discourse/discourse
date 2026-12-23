# frozen_string_literal: true

module JsonApiKit
  module OpenApi
    class Document
      Collision = Class.new(Error)

      OPENAPI_VERSION = "3.1.2"
      TITLE = "Discourse JSON:API"
      private_constant :OPENAPI_VERSION, :TITLE

      def initialize(endpoints: Endpoints.from_routes, version: Timeline.current)
        @endpoints = endpoints
        @version = version
      end

      def to_h = document.deep_dup

      private

      attr_reader :endpoints, :version

      def document = @document ||= build_document

      def build_document
        {
          "openapi" => OPENAPI_VERSION,
          "info" => info,
          "paths" => paths,
          "components" => components.to_h.presence,
        }.compact
      end

      def info = { "title" => TITLE, "version" => version.to_s }

      def paths = Paths.new(endpoints, components:, version:).to_h

      def components = @components ||= Components.new(edition: Edition.for(version))
    end
  end
end
