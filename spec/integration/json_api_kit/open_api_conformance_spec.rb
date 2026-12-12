# frozen_string_literal: true

RSpec.describe "OpenAPI 3.1.2 schema conformance", type: :request do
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

  let(:endpoints) { JsonApiKit::Endpoints.from_routes }
  let(:document) { JsonApiKit::OpenApi::Document.new(endpoints:).to_h }
  let(:conformance) { JsonApiKitMatchers::OpenApiConformance.new(document) }
  let(:schemer) { JSONSchemer.openapi(document) }

  describe "generated document structure" do
    let(:repeated_document) { JsonApiKit::OpenApi::Document.new(endpoints:).to_h }
    let(:reversed_document) { JsonApiKit::OpenApi::Document.new(endpoints: endpoints.reverse).to_h }
    let(:refs) { collect_refs(document) }

    it "passes OpenAPI 3.1.2 validation" do
      expect(schemer.validate.to_a).to be_empty
    end

    it "produces deterministic JSON primitives regardless of endpoint order", :aggregate_failures do
      expect(JSON.generate(document)).to eq(JSON.generate(repeated_document))
      expect(JSON.generate(document)).to eq(JSON.generate(reversed_document))
      expect(document).to eq(JSON.parse(JSON.generate(document)))
    end

    it "resolves every $ref and uses a component $ref for every media-type schema",
       :aggregate_failures do
      expect(refs).not_to be_empty
      refs.each do |ref|
        expect(document.dig(*ref.delete_prefix("#/").split("/"))).to be_present,
        "dangling $ref #{ref}"
      end

      document
        .fetch("paths")
        .each do |template, path_item|
          path_item.each do |method, operation|
            request_schema =
              operation.dig("requestBody", "content", JsonApiKit::MediaType::JSON_API, "schema")
            if request_schema
              expect(request_schema.keys).to eq(["$ref"]),
              "expected $ref for #{method.upcase} #{template} requestBody"
            end

            operation
              .fetch("responses")
              .each do |status, response_object|
                resolved =
                  JsonApiKitMatchers::OpenApiConformance.resolve_component(
                    document,
                    response_object,
                  )
                schema = resolved.dig("content", JsonApiKit::MediaType::JSON_API, "schema")
                next unless schema
                expect(schema.keys).to eq(["$ref"]),
                "expected $ref for #{method.upcase} #{template} #{status}"
              end
          end
        end
    end

    it "declares matching path parameters and unique (name, in) pairs on every operation",
       :aggregate_failures do
      document
        .fetch("paths")
        .each do |template, path_item|
          expected_path_params = template.scan(/\{([^}]+)\}/).flatten
          path_item.each do |method, operation|
            params =
              operation
                .fetch("parameters")
                .map { JsonApiKitMatchers::OpenApiConformance.resolve_component(document, it) }
            path_params = params.select { it["in"] == "path" }

            expect(path_params.map { it["name"] }).to eq(expected_path_params),
            "path parameter mismatch on #{method.upcase} #{template}"
            expect(path_params).to all(include("required" => true))

            pairs = params.map { [it["name"], it["in"]] }
            expect(pairs.uniq).to eq(pairs), "duplicate parameters on #{method.upcase} #{template}"
          end
        end
    end
  end

  describe "core GET /api/groups/{id} conformance" do
    fab!(:admin)
    fab!(:group) { Fabricate(:group, name: "engineering") }

    let(:headers) { { "HTTP_API_VERSION" => JsonApiKit::Timeline.current.to_s } }

    before do
      host! Discourse.current_hostname
      sign_in(admin)
    end

    it "validates 200 responses with full and sparse fieldsets", :aggregate_failures do
      get("/api/groups/#{group.id}", headers:)

      expect(response).to have_http_status(:ok)
      expect(response.headers["Content-Type"]).to include(
        JsonApiKit::Pagination::Profile::MEDIA_TYPE,
      )
      expect(response).to conform_to_open_api_response(conformance, :get, "/api/groups/{id}")

      get("/api/groups/#{group.id}", params: { fields: { groups: "name" } }, headers:)

      expect(response).to have_http_status(:ok)
      expect(response).to conform_to_open_api_response(conformance, :get, "/api/groups/{id}")
    end

    it "validates 400, 403, and 404 error responses", :aggregate_failures do
      get("/api/groups/#{group.id}", params: { sort: "name" }, headers:)
      expect(response).to have_http_status(:bad_request)
      expect(response).to conform_to_open_api_response(conformance, :get, "/api/groups/{id}")

      get("/api/groups/999999999", headers:)
      expect(response).to have_http_status(:not_found)
      expect(response).to conform_to_open_api_response(conformance, :get, "/api/groups/{id}")

      sign_in(Fabricate(:user))
      get("/api/groups/#{group.id}", headers:)
      expect(response).to have_http_status(:forbidden)
      expect(response).to conform_to_open_api_response(conformance, :get, "/api/groups/{id}")
    end

    context "when mutating a valid response body" do
      let(:valid_body) { JSON.parse(response.body) }
      let(:schema_ref) do
        document.dig(
          "paths",
          "/api/groups/{id}",
          "get",
          "responses",
          "200",
          "content",
          JsonApiKit::MediaType::JSON_API,
          "schema",
          "$ref",
        )
      end
      let(:validator) { schemer.ref(schema_ref) }

      before { get("/api/groups/#{group.id}", headers:) }

      it "rejects stray keys, missing links, missing included, and invalid document links",
         :aggregate_failures do
        expect(validator.valid?(valid_body)).to be(true)
        expect(validator.valid?(valid_body.merge("unexpected" => true))).to be(false)
        expect(
          validator.valid?(
            valid_body.merge(
              "data" => valid_body["data"].merge("attributes" => { "name" => "x", "extra" => 1 }),
            ),
          ),
        ).to be(false)
        expect(
          validator.valid?(valid_body.merge("data" => valid_body["data"].except("links"))),
        ).to be(false)
        expect(validator.valid?(valid_body.except("included"))).to be(false)
        expect(
          validator.valid?(valid_body.merge("links" => { "self" => "https://example.com" })),
        ).to be(false)
      end
    end
  end

  describe "temporal and decimal wire formats" do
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

    it "validates rendered BigDecimal and Time values against their OpenAPI schemas" do
      expect(
        JSONSchemer.openapi(measurement_doc).ref(schema_ref).validate(rendered).to_a,
      ).to be_empty
    end
  end
end
