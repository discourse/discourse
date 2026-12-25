# frozen_string_literal: true

RSpec.describe "JSON:API query runs", type: :request do
  fab!(:admin)
  fab!(:analysts) { Fabricate(:group, name: "analysts") }
  fab!(:query) do
    Fabricate(
      :query,
      name: "Parameterized report",
      sql: "-- [params]\n-- int :value = 10\nSELECT :value AS value",
      user: admin,
      last_run_at: nil,
    )
  end

  let(:user) { admin }
  let(:path) { "/api/data-explorer/query-runs" }
  let(:headers) do
    {
      "HTTP_API_VERSION" => JsonApiKit::Timeline.current.to_s,
      "CONTENT_TYPE" => JsonApiKit::MediaType::JSON_API,
    }
  end
  let(:attributes) { {} }
  let(:query_identifier) { { "type" => "queries", "id" => query.id.to_s } }
  let(:relationships) { { "query" => { "data" => query_identifier } } }
  let(:primary) do
    { "type" => "queryRuns", "attributes" => attributes, "relationships" => relationships }
  end
  let(:document) { { "data" => primary } }
  let(:parsed_body) { JSON.parse(response.body) }

  before do
    SiteSetting.data_explorer_enabled = true
    host! Discourse.current_hostname
    sign_in(user) if user
  end

  after { DiscourseDataExplorer::QueryRunner.invalidate(query.id) }

  describe "#create" do
    subject(:run_query) { post path, params: document.to_json, headers: }

    it "returns a created non-addressable query run resource", :aggregate_failures do
      run_query

      expect(response).to have_http_status(:created)
      expect(JsonApiKit::MediaType.new(response.media_type)).to be_json_api
      expect(response.headers).not_to have_key("Location")
      expect(parsed_body).not_to have_key("links")
      expect(parsed_body.fetch("data")).not_to have_key("links")
      expect(parsed_body.fetch("data")).to include(
        "type" => "queryRuns",
        "id" => a_string_matching(/\A[0-9a-f-]{36}\z/),
        "attributes" =>
          a_hash_including(
            "columns" => ["value"],
            "rows" => [[10]],
            "params" => {
            },
            "resultCount" => 1,
            "limit" => SiteSetting.data_explorer_query_result_limit,
            "explain" => false,
            "explainPlan" => nil,
            "relations" => {
            },
            "colrender" => {
            },
            "hiddenRelations" => {
            },
          ),
      )
      expect(parsed_body.dig("data", "attributes", "duration")).to be_a(Numeric)
    end

    context "when execution attributes are supplied" do
      let(:attributes) { { "params" => { "value" => 42 }, "limit" => 1, "explain" => true } }

      it "applies the supplied execution options", :aggregate_failures do
        run_query

        expect(response).to have_http_status(:created)
        expect(parsed_body.dig("data", "attributes")).to include(
          "rows" => [[42]],
          "params" => {
            "value" => "42",
          },
          "limit" => 1,
          "explain" => true,
          "explainPlan" => a_string_including("Result"),
        )
      end
    end

    context "when the request includes the query" do
      let(:path) { "#{super()}?include=query" }

      it "includes the query without relationship links", :aggregate_failures do
        run_query

        expect(response).to have_http_status(:created)
        expect(parsed_body.dig("data", "relationships", "query")).to eq(
          "data" => {
            "type" => "queries",
            "id" => query.id.to_s,
          },
        )
        expect(parsed_body.fetch("included")).to contain_exactly(
          a_hash_including(
            "type" => "queries",
            "id" => query.id.to_s,
            "attributes" => a_hash_including("name" => query.name, "sql" => query.sql),
          ),
        )
      end
    end

    context "when the user accesses the query through a group" do
      fab!(:member, :user)

      let(:user) { member }

      before do
        analysts.add(member)
        query.groups = [analysts]
      end

      it "runs the query without exposing explainPlan", :aggregate_failures do
        run_query

        expect(response).to have_http_status(:created)
        expect(parsed_body.dig("data", "attributes")).to include(
          "columns" => ["value"],
          "rows" => [[10]],
        )
        expect(parsed_body.dig("data", "attributes")).not_to have_key("explainPlan")
      end

      context "when the member requests an explain plan" do
        let(:attributes) { { "explain" => true } }

        it "returns forbidden", :aggregate_failures do
          run_query

          expect(response).to have_http_status(:forbidden)
          expect(parsed_body.fetch("errors")).to contain_exactly(
            a_hash_including("status" => "403", "title" => "Forbidden"),
          )
        end
      end
    end

    context "when the user has no access to the query" do
      fab!(:visitor, :user)

      let(:user) { visitor }

      it "returns not found", :aggregate_failures do
        run_query

        expect(response).to have_http_status(:not_found)
        expect(parsed_body.fetch("errors")).to contain_exactly(a_hash_including("status" => "404"))
      end
    end

    context "when the request is anonymous" do
      let(:user) { nil }

      it "returns forbidden", :aggregate_failures do
        run_query

        expect(response).to have_http_status(:forbidden)
        expect(parsed_body.fetch("errors")).to contain_exactly(
          a_hash_including("status" => "403", "title" => "Forbidden"),
        )
      end
    end

    context "when the query returns a SQL null cell" do
      let(:query) { Fabricate(:query, sql: "SELECT 10 AS value, NULL AS empty_cell", user: admin) }

      before { run_query }

      it "returns null in the result rows" do
        expect(parsed_body.dig("data", "attributes", "rows")).to eq([[10, nil]])
      end
    end

    # PluginDisabled is currently handled by ApplicationController as a legacy 404 JSON error.
    context "when the plugin is disabled", open_api: false do
      before { SiteSetting.data_explorer_enabled = false }

      it "returns not found" do
        run_query

        expect(response).to have_http_status(:not_found)
      end
    end

    context "when the query does not exist" do
      let(:query_identifier) do
        { "type" => "queries", "id" => DiscourseDataExplorer::Query.maximum(:id).next.to_s }
      end

      it "returns not found" do
        run_query

        expect(response).to have_http_status(:not_found)
      end
    end

    context "when the input is invalid" do
      let(:attributes) { { "limit" => DiscourseDataExplorer::QUERY_RESULT_MAX_LIMIT + 1 } }

      it "returns validation errors pointing to the invalid attribute", :aggregate_failures do
        run_query

        expect(response).to have_http_status(:unprocessable_entity)
        expect(parsed_body.fetch("errors")).to contain_exactly(
          a_hash_including(
            "status" => "422",
            "source" => {
              "pointer" => "/data/attributes/limit",
            },
          ),
        )
      end
    end

    context "when query execution fails" do
      let(:attributes) { { "params" => { "value" => "not_an_int" } } }

      it "returns an execution error", :aggregate_failures do
        run_query

        expect(response).to have_http_status(:unprocessable_entity)
        expect(JsonApiKit::MediaType.new(response.media_type)).to be_json_api
        expect(parsed_body.fetch("errors")).to contain_exactly(
          a_hash_including(
            "status" => "422",
            "title" => "Query execution failed",
            "detail" => a_string_including("'not_an_int' is an invalid int"),
          ),
        )
      end
    end

    context "when the API rate limit is exceeded" do
      let(:api_key) { Fabricate(:api_key, user: admin) }
      let(:user) { nil }
      let(:headers) do
        super().merge("HTTP_API_KEY" => api_key.key, "HTTP_API_USERNAME" => admin.username)
      end

      before do
        global_setting :max_data_explorer_api_reqs_per_10_seconds, 1
        global_setting :max_data_explorer_api_req_mode, "block"
        RateLimiter.enable
        freeze_time
        post path, params: document.to_json, headers:
      end

      after { RateLimiter.disable }

      it "returns a rate limit error", :aggregate_failures do
        run_query

        expect(response).to have_http_status(:too_many_requests)
        expect(JsonApiKit::MediaType.new(response.media_type)).to be_json_api
        expect(response.headers["Retry-After"]).to eq("10")
        expect(parsed_body.fetch("errors")).to contain_exactly(
          a_hash_including("status" => "429", "title" => "Too many requests"),
        )
      end
    end
  end
end
