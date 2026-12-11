# frozen_string_literal: true

RSpec.describe "Data Explorer OpenAPI 3.1.2 conformance", type: :request do
  fab!(:admin)
  fab!(:group) { Fabricate(:group, name: "analysts") }
  fab!(:other_group, :group)
  fab!(:query) do
    Fabricate(
      :query,
      name: "Conformance query",
      description: nil,
      sql: "-- [params]\n-- int :value = 10\nSELECT :value AS value, NULL AS empty_cell",
      user: admin,
      last_run_at: nil,
    )
  end

  let(:endpoints) { JsonApiKit::Endpoints.from_routes }
  let(:document) { JsonApiKit::OpenApi::Document.new(endpoints:).to_h }
  let(:conformance) { JsonApiKitMatchers::OpenApiConformance.new(document) }
  let(:read_headers) { { "HTTP_API_VERSION" => JsonApiKit::Timeline.current.to_s } }
  let(:write_headers) { read_headers.merge("CONTENT_TYPE" => JsonApiKit::MediaType::JSON_API) }

  before do
    SiteSetting.data_explorer_enabled = true
    host! Discourse.current_hostname
    sign_in(admin)
    query.groups = [group]
  end

  after { DiscourseDataExplorer::QueryRunner.invalidate(query.id) }

  describe "discovered route coverage" do
    let(:discovered_operations) do
      endpoints
        .select { it.path.to_s.start_with?("/api/data-explorer/") }
        .map { [it.http_method.to_s.downcase, it.path.template { "{#{it}}" }] }
        .sort
    end
    let(:expected_operations) do
      [
        %w[get /api/data-explorer/cached_results/{id}],
        %w[get /api/data-explorer/queries],
        %w[post /api/data-explorer/queries],
        %w[get /api/data-explorer/queries/{id}],
        %w[patch /api/data-explorer/queries/{id}],
        %w[delete /api/data-explorer/queries/{id}],
        %w[get /api/data-explorer/queries/{id}/cached-result],
        %w[get /api/data-explorer/queries/{id}/groups],
        %w[get /api/data-explorer/queries/{id}/relationships/cached-result],
        %w[get /api/data-explorer/queries/{id}/relationships/groups],
        %w[post /api/data-explorer/queries/{id}/relationships/groups],
        %w[patch /api/data-explorer/queries/{id}/relationships/groups],
        %w[delete /api/data-explorer/queries/{id}/relationships/groups],
        %w[post /api/data-explorer/queries/{id}/restore],
        %w[post /api/data-explorer/query-runs],
      ].sort
    end

    it "covers every Data Explorer operation discovered from routes" do
      expect(discovered_operations).to eq(expected_operations)
    end
  end

  describe "GET /api/data-explorer/queries" do
    let(:template) { "/api/data-explorer/queries" }

    it "validates paginated responses with includes, item cursors, and cursor profile",
       :aggregate_failures do
      get(
        "/api/data-explorer/queries",
        params: {
          include: "user,groups",
          page: {
            size: 1,
            itemCursors: true,
          },
        },
        headers: read_headers,
      )

      expect(response).to have_http_status(:ok)
      expect(response.headers["Content-Type"]).to include(
        JsonApiKit::Pagination::Profile::MEDIA_TYPE,
      )
      expect(response).to conform_to_open_api_response(conformance, :get, template)
    end
  end

  describe "GET /api/data-explorer/queries/{id}" do
    let(:template) { "/api/data-explorer/queries/{id}" }

    it "validates individual query responses with nullable attributes", :aggregate_failures do
      get("/api/data-explorer/queries/#{query.id}", headers: read_headers)

      expect(response).to have_http_status(:ok)
      expect(response).to conform_to_open_api_response(conformance, :get, template)
    end
  end

  describe "POST /api/data-explorer/queries" do
    let(:template) { "/api/data-explorer/queries" }
    let(:payload) do
      {
        "data" => {
          "type" => "queries",
          "attributes" => {
            "name" => "Created report",
            "description" => nil,
            "sql" => "SELECT 1",
            "tags" => ["staff"],
          },
          "relationships" => {
            "groups" => {
              "data" => [{ "type" => "groups", "id" => group.id.to_s }],
            },
          },
        },
      }
    end

    it "validates accepted create requests and 201 responses", :aggregate_failures do
      post("/api/data-explorer/queries", params: payload.to_json, headers: write_headers)

      expect(response).to have_http_status(:created)
      expect(payload).to conform_to_open_api_request(conformance, :post, template)
      expect(response).to conform_to_open_api_response(conformance, :post, template)
    end

    context "when validation fails" do
      let(:payload) { { "data" => { "type" => "queries", "attributes" => { "name" => "" } } } }

      it "validates 422 error responses", :aggregate_failures do
        post("/api/data-explorer/queries", params: payload.to_json, headers: write_headers)

        expect(response).to have_http_status(:unprocessable_entity)
        expect(response).to conform_to_open_api_response(conformance, :post, template)
      end
    end
  end

  describe "PATCH /api/data-explorer/queries/{id}" do
    let(:template) { "/api/data-explorer/queries/{id}" }
    let(:payload) do
      {
        "data" => {
          "type" => "queries",
          "id" => query.id.to_s,
          "attributes" => {
            "name" => "Updated report",
            "description" => "Now described",
          },
        },
      }
    end

    it "validates accepted update requests and 200 responses", :aggregate_failures do
      patch(
        "/api/data-explorer/queries/#{query.id}",
        params: payload.to_json,
        headers: write_headers,
      )

      expect(response).to have_http_status(:ok)
      expect(payload).to conform_to_open_api_request(conformance, :patch, template)
      expect(response).to conform_to_open_api_response(conformance, :patch, template)
    end
  end

  describe "DELETE /api/data-explorer/queries/{id} and POST /restore" do
    it "validates 204 delete and 200 restore responses", :aggregate_failures do
      delete("/api/data-explorer/queries/#{query.id}", headers: read_headers)

      expect(response).to have_http_status(:no_content)
      expect(response).to conform_to_open_api_response(
        conformance,
        :delete,
        "/api/data-explorer/queries/{id}",
      )

      post("/api/data-explorer/queries/#{query.id}/restore", headers: read_headers)

      expect(response).to have_http_status(:ok)
      expect(response).to conform_to_open_api_response(
        conformance,
        :post,
        "/api/data-explorer/queries/{id}/restore",
      )
    end
  end

  describe "POST /api/data-explorer/query-runs" do
    let(:template) { "/api/data-explorer/query-runs" }
    let(:explain) { false }
    let(:payload) do
      {
        "data" => {
          "type" => "queryRuns",
          "attributes" => {
            "params" => {
              "value" => 42,
            },
            "explain" => explain,
          },
          "relationships" => {
            "query" => {
              "data" => {
                "type" => "queries",
                "id" => query.id.to_s,
              },
            },
          },
        },
      }
    end

    it "validates non-addressable query run responses with null explainPlan and SQL null cells",
       :aggregate_failures do
      post("/api/data-explorer/query-runs", params: payload.to_json, headers: write_headers)

      expect(response).to have_http_status(:created)
      expect(response.headers).not_to have_key("Location")
      expect(payload).to conform_to_open_api_request(conformance, :post, template)
      expect(response).to conform_to_open_api_response(conformance, :post, template)
    end

    context "when explain is requested" do
      let(:explain) { true }

      it "validates responses containing an explainPlan string", :aggregate_failures do
        post("/api/data-explorer/query-runs", params: payload.to_json, headers: write_headers)

        expect(response).to have_http_status(:created)
        expect(payload).to conform_to_open_api_request(conformance, :post, template)
        expect(response).to conform_to_open_api_response(conformance, :post, template)
      end
    end
  end

  describe "cached result endpoints" do
    let(:params_filter) { { "value" => "42" }.to_json }

    context "when no cached result exists" do
      it "validates null to-one related and linkage responses", :aggregate_failures do
        get("/api/data-explorer/queries/#{query.id}/cached-result", headers: read_headers)
        expect(response).to have_http_status(:ok)
        expect(response).to conform_to_open_api_response(
          conformance,
          :get,
          "/api/data-explorer/queries/{id}/cached-result",
        )

        get(
          "/api/data-explorer/queries/#{query.id}/relationships/cached-result",
          headers: read_headers,
        )
        expect(response).to have_http_status(:ok)
        expect(response).to conform_to_open_api_response(
          conformance,
          :get,
          "/api/data-explorer/queries/{id}/relationships/cached-result",
        )
      end
    end

    context "when a cached result exists" do
      let(:cached_entry) do
        DiscourseDataExplorer::QueryRunner.cached_entry(
          query,
          { "value" => "42" },
          current_user: admin,
        )
      end

      before do
        DiscourseDataExplorer::QueryRunner.run(query, { "value" => "42" }, current_user: admin)
      end

      it "validates included, individual, related, and linkage cached result responses",
         :aggregate_failures do
        get(
          "/api/data-explorer/queries/#{query.id}",
          params: {
            include: "cachedResult",
            filter: {
              "cachedResult.params" => params_filter,
            },
          },
          headers: read_headers,
        )
        expect(response).to have_http_status(:ok)
        expect(response).to conform_to_open_api_response(
          conformance,
          :get,
          "/api/data-explorer/queries/{id}",
        )

        get("/api/data-explorer/cached_results/#{cached_entry.id}", headers: read_headers)
        expect(response).to have_http_status(:ok)
        expect(response).to conform_to_open_api_response(
          conformance,
          :get,
          "/api/data-explorer/cached_results/{id}",
        )

        get(
          "/api/data-explorer/queries/#{query.id}/cached-result",
          params: {
            filter: {
              params: params_filter,
            },
          },
          headers: read_headers,
        )
        expect(response).to have_http_status(:ok)
        expect(response).to conform_to_open_api_response(
          conformance,
          :get,
          "/api/data-explorer/queries/{id}/cached-result",
        )

        get(
          "/api/data-explorer/queries/#{query.id}/relationships/cached-result",
          params: {
            filter: {
              params: params_filter,
            },
          },
          headers: read_headers,
        )
        expect(response).to have_http_status(:ok)
        expect(response).to conform_to_open_api_response(
          conformance,
          :get,
          "/api/data-explorer/queries/{id}/relationships/cached-result",
        )
      end
    end
  end

  describe "query group relationship endpoints" do
    let(:linkage_template) { "/api/data-explorer/queries/{id}/relationships/groups" }
    let(:member_payload) { { "data" => [{ "type" => "groups", "id" => other_group.id.to_s }] } }
    let(:empty_payload) { { "data" => [] } }

    it "validates related groups and linkage reads", :aggregate_failures do
      get("/api/data-explorer/queries/#{query.id}/groups", headers: read_headers)
      expect(response).to have_http_status(:ok)
      expect(response).to conform_to_open_api_response(
        conformance,
        :get,
        "/api/data-explorer/queries/{id}/groups",
      )

      get(
        "/api/data-explorer/queries/#{query.id}/relationships/groups",
        params: {
          page: {
            itemCursors: true,
          },
        },
        headers: read_headers,
      )
      expect(response).to have_http_status(:ok)
      expect(response).to conform_to_open_api_response(conformance, :get, linkage_template)
    end

    it "validates POST, DELETE, and PATCH linkage writes", :aggregate_failures do
      post(
        "/api/data-explorer/queries/#{query.id}/relationships/groups",
        params: member_payload.to_json,
        headers: write_headers,
      )
      expect(response).to have_http_status(:no_content)
      expect(member_payload).to conform_to_open_api_request(conformance, :post, linkage_template)
      expect(response).to conform_to_open_api_response(conformance, :post, linkage_template)

      delete(
        "/api/data-explorer/queries/#{query.id}/relationships/groups",
        params: member_payload.to_json,
        headers: write_headers,
      )
      expect(response).to have_http_status(:no_content)
      expect(member_payload).to conform_to_open_api_request(conformance, :delete, linkage_template)
      expect(response).to conform_to_open_api_response(conformance, :delete, linkage_template)

      patch(
        "/api/data-explorer/queries/#{query.id}/relationships/groups",
        params: empty_payload.to_json,
        headers: write_headers,
      )
      expect(response).to have_http_status(:no_content)
      expect(empty_payload).to conform_to_open_api_request(conformance, :patch, linkage_template)
      expect(response).to conform_to_open_api_response(conformance, :patch, linkage_template)
    end
  end
end
