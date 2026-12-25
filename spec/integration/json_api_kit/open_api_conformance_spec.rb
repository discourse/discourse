# frozen_string_literal: true

RSpec.describe "OpenAPI 3.1.2 schema conformance" do
  let(:endpoints) { JsonApiKit::Endpoints.from_routes }
  let(:document) { JsonApiKit::OpenApi::Document.new(endpoints:).to_h }
  let(:schemer) { JSONSchemer.openapi(document) }

  describe "generated document structure" do
    subject(:generated_document) { document }

    let(:repeated_document) { JsonApiKit::OpenApi::Document.new(endpoints:).to_h }
    let(:reversed_document) { JsonApiKit::OpenApi::Document.new(endpoints: endpoints.reverse).to_h }
    let(:refs) { collect_refs(generated_document) }
    let(:dangling_refs) do
      refs.reject { generated_document.dig(*it.delete_prefix("#/").split("/")).present? }
    end
    let(:operations) do
      generated_document
        .fetch("paths")
        .flat_map do |template, path_item|
          path_item.map { |method, operation| [template, method, operation] }
        end
    end
    let(:inline_media_schemas) do
      operations.flat_map do |template, method, operation|
        media_schemas_for(operation).reject { it&.keys == ["$ref"] }.map { "#{method} #{template}" }
      end
    end
    let(:path_parameter_mismatches) do
      operations.reject do |template, _method, operation|
        expected = template.scan(/\{([^}]+)\}/).flatten.uniq
        path_params = resolved_parameters(operation).select { it["in"] == "path" }
        path_params.map { it["name"] } == expected && path_params.all? { it["required"] == true }
      end
    end
    let(:duplicate_parameters) do
      operations.select do |_template, _method, operation|
        pairs = resolved_parameters(operation).map { [it["name"], it["in"]] }
        pairs.uniq != pairs
      end
    end

    def collect_refs(node, refs = [])
      case node
      when Hash
        refs << node["$ref"] if node["$ref"].is_a?(String)
        node.each_value { collect_refs(it, refs) }
      when Array
        node.each { collect_refs(it, refs) }
      end
      refs
    end

    def resolved_parameters(operation)
      operation
        .fetch("parameters")
        .map { JsonApiKitSupport::OpenApiConformance.resolve_component(generated_document, it) }
    end

    def media_schemas_for(operation)
      schemas = []
      request_content = operation.dig("requestBody", "content")
      if request_content&.key?(JsonApiKit::MediaType::JSON_API)
        schemas << request_content.dig(JsonApiKit::MediaType::JSON_API, "schema")
      end

      operation
        .fetch("responses")
        .each_value do |response_object|
          resolved =
            JsonApiKitSupport::OpenApiConformance.resolve_component(
              generated_document,
              response_object,
            )
          content = resolved["content"]
          next unless content&.key?(JsonApiKit::MediaType::JSON_API)

          schemas << content.dig(JsonApiKit::MediaType::JSON_API, "schema")
        end

      schemas
    end

    it "passes OpenAPI 3.1.2 validation" do
      expect(schemer.validate.to_a).to be_empty
    end

    it "produces identical JSON across repeated runs" do
      expect(JSON.generate(generated_document)).to eq(JSON.generate(repeated_document))
    end

    it "produces identical JSON regardless of endpoint order" do
      expect(JSON.generate(generated_document)).to eq(JSON.generate(reversed_document))
    end

    it "contains only JSON primitives" do
      expect(generated_document).to eq(JSON.parse(JSON.generate(generated_document)))
    end

    it "contains at least one component reference" do
      expect(refs).not_to be_empty
    end

    it "resolves every component reference" do
      expect(dangling_refs).to be_empty
    end

    it "uses a component reference for every JSON:API media type" do
      expect(inline_media_schemas).to be_empty
    end

    it "declares required path parameters matching every path template" do
      expect(path_parameter_mismatches).to be_empty
    end

    it "declares unique parameters on every operation" do
      expect(duplicate_parameters).to be_empty
    end
  end

  describe "temporal and decimal wire formats" do
    subject(:validator) { JSONSchemer.openapi(measurement_doc).ref(schema_ref) }

    let(:record_class) { Data.define(:id, :amount, :recorded_at) }
    let(:measurement_resource) do
      Class.new(JsonApiKit::Resource) do
        type :measurements
        adapter JsonApiKit::Adapter
        addressable false
        attribute :amount, :decimal
        attribute :recorded_at, :time
      end
    end
    let(:controller) do
      owner = measurement_resource
      Class.new(JsonApiKit::BaseController) { resource owner }
    end
    let(:endpoint) do
      JsonApiKit::Endpoint.new(
        path: JsonApiKit::Endpoint::Path.new("/api/measurements/:id"),
        http_method: JsonApiKit::HttpMethod::GET,
        controller:,
        action_name: "show",
        operation: JsonApiKit::Operation::Individual.new(resource: measurement_resource),
      )
    end
    let(:measurement_doc) { JsonApiKit::OpenApi::Document.new(endpoints: [endpoint]).to_h }
    let(:record) do
      record_class.new(
        id: 1,
        amount: BigDecimal("12.34"),
        recorded_at: Time.utc(2026, 12, 11, 10, 30, 0),
      )
    end
    let(:client) do
      JsonApiKit::Client.new(
        guardian: Guardian.new,
        edition: JsonApiKit::Edition.current,
        urls:
          JsonApiKit::Urls.new(
            base: "https://example.com/api",
            current: "https://example.com/api/measurements/1",
          ),
      )
    end
    let(:rendered) do
      resource = measurement_resource.new(guardian: client.guardian, edition: client.edition)
      input = JsonApiKit::Request::Input::Individual.new({}, resource:, edition: client.edition)
      JSON.parse(
        JsonApiKit::Document::Individual.from(record, resource:, input:, client:).to_h.to_json,
      )
    end
    let(:schema_ref) do
      measurement_doc.dig(
        "paths",
        "/api/measurements/{id}",
        "get",
        "responses",
        "200",
        "content",
        JsonApiKit::MediaType::JSON_API,
        "schema",
        "$ref",
      )
    end

    it "accepts rendered BigDecimal and Time values" do
      expect(validator).to be_valid(rendered)
    end
  end
end
