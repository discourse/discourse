# frozen_string_literal: true

require "json_schemer"

module JsonApiKitMatchers
  class OpenApiConformance
    def self.resolve_component(document, object)
      return object unless object.is_a?(Hash) && object.key?("$ref")

      tokens = object.fetch("$ref").delete_prefix("#/").split("/")
      document.dig(*tokens)
    end

    def initialize(document)
      @document = document
      @schemer = JSONSchemer.openapi(document)
    end

    def response_errors(template:, method:, response:)
      operation = document.dig("paths", template, method.to_s.downcase)
      return ["undocumented operation #{method.to_s.upcase} #{template}"] unless operation

      status = response.status.to_s
      response_object = self.class.resolve_component(document, operation.dig("responses", status))
      unless response_object
        return ["undocumented status #{status} for #{method.to_s.upcase} #{template}"]
      end

      header_errors = check_success_headers(response_object, response)
      return header_errors + check_no_content(response_object, response) if status == "204"

      unless JsonApiKit::MediaType.new(response.media_type).json_api?
        return ["expected #{JsonApiKit::MediaType::JSON_API}, got #{response.media_type.inspect}"]
      end

      ref = response_object.dig("content", JsonApiKit::MediaType::JSON_API, "schema", "$ref")
      return ["missing schema $ref for #{method.to_s.upcase} #{template} #{status}"] unless ref

      header_errors + schemer.ref(ref).validate(JSON.parse(response.body)).map(&:to_h)
    end

    def request_errors(template:, method:, payload:)
      ref =
        document.dig(
          "paths",
          template,
          method.to_s.downcase,
          "requestBody",
          "content",
          JsonApiKit::MediaType::JSON_API,
          "schema",
          "$ref",
        )
      return ["missing requestBody schema $ref for #{method.to_s.upcase} #{template}"] unless ref

      data = payload.is_a?(String) ? JSON.parse(payload) : payload
      schemer.ref(ref).validate(data).map(&:to_h)
    end

    private

    attr_reader :document, :schemer

    def check_success_headers(response_object, response)
      headers = response_object["headers"] || {}
      errors = []
      if headers.key?("Api-Version") && response.headers["Api-Version"].blank?
        errors << "missing Api-Version response header"
      end
      if headers.key?("Location") && response.headers["Location"].blank?
        errors << "missing Location response header"
      end
      errors
    end

    def check_no_content(response_object, response)
      errors = []
      errors << "expected empty body for 204" unless response.body.empty?
      errors << "204 must not declare content" if response_object.key?("content")
      errors
    end
  end
end

RSpec::Matchers.define :conform_to_open_api_response do |conformance, method, template|
  match do |response|
    @errors = conformance.response_errors(template:, method:, response:)
    @errors.empty?
  end

  failure_message do |response|
    "Expected #{method.to_s.upcase} #{template} (#{response.status}) to conform to OpenAPI, " \
      "but found errors:\n#{@errors.join("\n")}"
  end
end

RSpec::Matchers.define :conform_to_open_api_request do |conformance, method, template|
  match do |payload|
    @errors = conformance.request_errors(template:, method:, payload:)
    @errors.empty?
  end

  failure_message do
    "Expected #{method.to_s.upcase} #{template} request payload to conform to OpenAPI, " \
      "but found errors:\n#{@errors.join("\n")}"
  end
end
