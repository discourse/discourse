# frozen_string_literal: true

module JsonApiKitSupport
  class OpenApiConformance
    class << self
      def for(version)
        @by_version ||= {}
        @by_version[version] ||= new(JsonApiKit::OpenApi::Document.new(version:).to_h)
      end

      def template_for(request)
        raw_pattern = request.route_uri_pattern
        return unless raw_pattern

        path = JsonApiKit::Endpoint::Path.new(raw_pattern.delete_suffix("(.:format)"))
        if path.dynamic?(:relationship)
          path = path.resolve(:relationship, request.path_parameters.fetch(:relationship))
        end
        path.template { "{#{it}}" }
      end

      def resolve_version(request)
        JsonApiKit::Timeline.resolve(request.headers[JsonApiKit::ApiVersion::HEADER])
      rescue JsonApiKit::ApiVersion::Refusal
        nil
      end

      def resolve_component(document, object)
        return object unless object.is_a?(Hash) && object.key?("$ref")

        tokens = object.fetch("$ref").delete_prefix("#/").split("/")
        document.dig(*tokens)
      end
    end

    def initialize(document)
      require "json_schemer"
      @document = document
      @schemer = JSONSchemer.openapi(document)
    end

    def exchange_errors(request:, response:, expected_version: nil)
      template = self.class.template_for(request)
      return ["unrouted JSON:API request #{request.method} #{request.path}"] unless template

      method = request.method
      errors = response_errors(template:, method:, response:, expected_version:)
      if (200..299).cover?(response.status) && operation_has_request_body?(template:, method:)
        errors += request_errors(template:, method:, payload: request.raw_post)
      end
      errors
    end

    def response_errors(template:, method:, response:, expected_version: nil)
      operation = operation_for(template:, method:)
      return ["undocumented operation #{method.to_s.upcase} #{template}"] unless operation

      status = response.status.to_s
      response_object = self.class.resolve_component(document, operation.dig("responses", status))
      unless response_object
        return ["undocumented status #{status} for #{method.to_s.upcase} #{template}"]
      end

      header_errors = check_headers(response_object, response, expected_version:)
      return header_errors + check_no_content(response_object, response) if status == "204"

      unless JsonApiKit::MediaType.new(response.media_type).json_api?
        return(
          header_errors +
            ["expected #{JsonApiKit::MediaType::JSON_API}, got #{response.media_type.inspect}"]
        )
      end

      ref = response_object.dig("content", JsonApiKit::MediaType::JSON_API, "schema", "$ref")
      unless ref
        return(
          header_errors + ["missing schema $ref for #{method.to_s.upcase} #{template} #{status}"]
        )
      end

      header_errors + validate_json(ref, response.body)
    end

    def request_errors(template:, method:, payload:)
      ref = request_schema_ref(template:, method:)
      return ["missing requestBody schema $ref for #{method.to_s.upcase} #{template}"] unless ref

      validate_json(ref, payload)
    end

    private

    attr_reader :document, :schemer

    def operation_for(template:, method:) = document.dig("paths", template, method.to_s.downcase)

    def operation_has_request_body?(template:, method:)
      operation_for(template:, method:)&.key?("requestBody")
    end

    def request_schema_ref(template:, method:)
      operation_for(template:, method:)&.dig(
        "requestBody",
        "content",
        JsonApiKit::MediaType::JSON_API,
        "schema",
        "$ref",
      )
    end

    def validate_json(ref, payload)
      data = payload.is_a?(String) ? JSON.parse(payload) : payload
      schemer.ref(ref).validate(data).map(&:to_h)
    rescue JSON::ParserError => error
      ["invalid JSON payload: #{error.message}"]
    end

    def check_headers(response_object, response, expected_version:)
      headers = response_object["headers"] || {}
      errors = []

      if headers.key?("Api-Version")
        actual = response.headers["Api-Version"]
        if actual.blank?
          errors << "missing Api-Version response header"
        elsif expected_version && actual != expected_version.to_s
          errors << "expected Api-Version #{expected_version}, got #{actual.inspect}"
        end
      end

      if headers.key?("Location") && response.headers["Location"].blank?
        errors << "missing Location response header"
      end

      headers.each do |name, definition|
        actual = response.headers[name]
        next if actual.nil?

        schema = self.class.resolve_component(document, definition)&.fetch("schema", nil)
        next unless schema

        errors += check_header_schema(name, actual, schema)
      end

      errors
    end

    def check_header_schema(name, value, schema)
      case schema["type"]
      when "integer"
        unless /\A-?\d+\z/.match?(value)
          return ["expected integer header #{name}, got #{value.inspect}"]
        end

        parsed = Integer(value, 10)
        min = schema["minimum"]
        return ["expected #{name} >= #{min}, got #{parsed}"] if min && parsed < min
      end
      []
    end

    def check_no_content(response_object, response)
      errors = []
      errors << "expected empty body for 204" unless response.body.empty?
      errors << "204 must not declare content" if response_object.key?("content")
      errors
    end
  end

  module OpenApiSessionValidation
    def process(...)
      super.tap do
        next unless controller.is_a?(JsonApiKit::EndpointController)

        resolved_version = OpenApiConformance.resolve_version(request)
        conformance = OpenApiConformance.for(resolved_version || JsonApiKit::Timeline.current)
        errors =
          conformance.exchange_errors(request:, response:, expected_version: resolved_version)
        if errors.any?
          raise RSpec::Expectations::ExpectationNotMetError,
                "Expected #{request.method} #{request.path} (#{response.status}) to conform to OpenAPI:\n" \
                  "#{errors.join("\n")}"
        end
      end
    end
  end
end

RSpec.configure do |config|
  config.define_derived_metadata(file_path: %r{/spec/integration/json_api_kit/}) do |meta|
    meta[:open_api] = false unless meta.key?(:open_api)
  end

  config.before(:each, type: :request) do |example|
    next if example.metadata[:open_api] == false
    next if integration_session.is_a?(JsonApiKitSupport::OpenApiSessionValidation)

    integration_session.singleton_class.prepend(JsonApiKitSupport::OpenApiSessionValidation)
  end
end
