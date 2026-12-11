# frozen_string_literal: true

module JsonApiKit
  module OpenApi
    class Document
      Collision = Class.new(Error)

      OPENAPI_VERSION = "3.1.2"
      TITLE = "Discourse JSON:API"
      METHOD_ORDER = %w[get post patch delete].freeze
      private_constant :OPENAPI_VERSION, :TITLE, :METHOD_ORDER

      def initialize(endpoints: Endpoints.from_routes, version: Timeline.current)
        @endpoints = endpoints
        @version = version
      end

      def to_h
        components = Components.new(edition: Edition.for(version))
        paths = build_paths(components)
        built_components = components.to_h

        document = {
          "openapi" => OPENAPI_VERSION,
          "info" => {
            "title" => TITLE,
            "version" => version.to_s,
          },
          "paths" => paths,
        }
        document["components"] = built_components if built_components.any?
        document
      end

      private

      attr_reader :endpoints, :version

      def build_paths(components)
        endpoints_by_template = group_endpoints
        endpoints_by_template.keys.sort.to_h do |template|
          operations =
            endpoints_by_template
              .fetch(template)
              .sort_by { |method, _| METHOD_ORDER.index(method) || METHOD_ORDER.size }
              .to_h do |method, endpoint|
                [method, Operation.new(endpoint, components:, version:).to_h]
              end
          [template, operations]
        end
      end

      def group_endpoints
        endpoints
          .group_by { it.path.template { "{}" } }
          .each_value
          .each_with_object({}) do |shape_endpoints, endpoints_by_template|
            template = verify_templates!(shape_endpoints)
            endpoints_by_template[template] = index_by_method!(template, shape_endpoints)
          end
      end

      def verify_templates!(shape_endpoints)
        first_endpoint = shape_endpoints.first
        first_template = path_template(first_endpoint)
        conflict = shape_endpoints.find { path_template(it) != first_template }
        if conflict
          raise Collision,
                "conflicting path templates for the same shape: " \
                  "#{describe(first_endpoint)} and #{describe(conflict)}."
        end
        first_template
      end

      def index_by_method!(template, shape_endpoints)
        shape_endpoints.each_with_object({}) do |endpoint, by_method|
          method = endpoint.http_method.to_s.downcase
          if (existing_endpoint = by_method[method])
            raise Collision,
                  "duplicate endpoint for #{method.upcase} #{template}: " \
                    "#{describe(existing_endpoint)} and #{describe(endpoint)}."
          end
          by_method[method] = endpoint
        end
      end

      def path_template(endpoint) = endpoint.path.template { "{#{it}}" }

      def describe(endpoint)
        "#{endpoint.http_method} #{endpoint.path} (#{endpoint.controller}##{endpoint.action_name})"
      end
    end
  end
end
