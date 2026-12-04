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

    context "when boolean and array query parameters are supplied" do
      fab!(:query) do
        Fabricate(
          :query,
          name: "Typed params report",
          sql:
            "-- [params]\n-- boolean :flag = true\n-- int_list :ids\nSELECT :flag AS flag, ARRAY[:ids] AS ids",
          user: admin,
          last_run_at: nil,
        )
      end

      let(:attributes) { { "params" => { "flag" => false, "ids" => [1, 2] } } }

      it "normalizes JSON booleans and arrays for SQL execution", :aggregate_failures do
        run_query

        expect(response).to have_http_status(:created)
        expect(parsed_body.dig("data", "attributes")).to include(
          "rows" => [[false, "{1,2}"]],
          "params" => {
            "flag" => "false",
            "ids" => "1,2",
          },
        )
      end
    end

    context "when limit is zero" do
      let(:attributes) { { "limit" => 0 } }

      it "returns columns with no rows", :aggregate_failures do
        run_query

        expect(response).to have_http_status(:created)
        expect(parsed_body.dig("data", "attributes")).to include(
          "columns" => ["value"],
          "rows" => [],
          "resultCount" => 0,
          "limit" => 0,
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

    context "when the request includes a nested query relationship" do
      let(:path) { "#{super()}?include=query.groups" }

      it "refuses the include path without running the query", :aggregate_failures do
        expect { run_query }.not_to change { query.reload.last_run_at }
        expect(response).to have_http_status(:bad_request)
        expect(parsed_body.fetch("errors")).to contain_exactly(
          a_hash_including("status" => "400", "source" => { "parameter" => "include" }),
        )
      end
    end

    context "when the request selects a sparse fieldset" do
      let(:path) { "#{super()}?fields[queryRuns]=columns,rows" }

      it "returns only the requested attributes", :aggregate_failures do
        run_query

        expect(response).to have_http_status(:created)
        expect(parsed_body.dig("data", "attributes")).to eq(
          "columns" => ["value"],
          "rows" => [[10]],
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

      context "when the request includes the query" do
        let(:path) { "#{super()}?include=query" }

        it "omits admin-only attributes from the included query", :aggregate_failures do
          run_query

          expect(response).to have_http_status(:created)
          expect(parsed_body.fetch("included").sole.fetch("attributes")).not_to have_key("sql")
        end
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

      context "when the query returns restricted post relations" do
        fab!(:private_post) do
          Fabricate(:private_message_post, raw: "Private content that must not leak.")
        end
        fab!(:visible_post) { Fabricate(:post, raw: "Public content that may render.") }
        fab!(:query) do
          Fabricate(
            :query,
            sql:
              "SELECT #{private_post.id} AS post_id UNION ALL SELECT #{visible_post.id} AS post_id",
            user: admin,
          )
        end

        it "filters out relations the user cannot see", :aggregate_failures do
          run_query

          expect(response).to have_http_status(:created)
          expect(parsed_body.dig("data", "attributes", "relations", "post")).to contain_exactly(
            a_hash_including("id" => visible_post.id),
          )
          expect(response.body).not_to include(private_post.raw)
        end
      end

      context "when a query parameter is invalid" do
        let(:attributes) { { "params" => { "value" => "not_an_int" } } }

        it "returns the parameter validation message", :aggregate_failures do
          run_query

          expect(response).to have_http_status(:unprocessable_entity)
          expect(parsed_body.fetch("errors")).to contain_exactly(
            a_hash_including(
              "status" => "422",
              "title" => "Query execution failed",
              "detail" => a_string_including("'not_an_int' is an invalid int"),
            ),
          )
          expect(response.body).not_to include("ValidationError")
        end
      end

      context "when query execution hits a database error" do
        fab!(:query) do
          Fabricate(:query, sql: "SELECT missing_secret_column FROM posts", user: admin)
        end

        it "returns a generic execution error without SQL details", :aggregate_failures do
          run_query

          expect(response).to have_http_status(:unprocessable_entity)
          expect(parsed_body.fetch("errors")).to contain_exactly(
            a_hash_including(
              "status" => "422",
              "title" => "Query execution failed",
              "detail" => "The query could not be run.",
            ),
          )
          expect(response.body).not_to include("missing_secret_column")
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

      context "when the user also requests an explain plan" do
        let(:attributes) { { "explain" => true } }

        it "returns not found" do
          run_query

          expect(response).to have_http_status(:not_found)
        end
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

    context "when the plugin is disabled" do
      before { SiteSetting.data_explorer_enabled = false }

      it "refuses execution", :aggregate_failures do
        expect { run_query }.not_to change { query.reload.last_run_at }
        expect(response).to have_http_status(:not_found)
      end
    end

    context "when the query is hidden" do
      before { query.update!(hidden: true) }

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

    context "when the query relationship is omitted" do
      let(:primary) { super().except("relationships") }

      it "points to the data object", :aggregate_failures do
        run_query

        expect(response).to have_http_status(:unprocessable_entity)
        expect(parsed_body.fetch("errors")).to contain_exactly(
          a_hash_including(
            "status" => "422",
            "title" => "Invalid input",
            "source" => {
              "pointer" => "/data",
            },
          ),
        )
      end
    end

    context "when the query relationship data is null" do
      let(:query_identifier) { nil }

      it "points to the query relationship data", :aggregate_failures do
        run_query

        expect(response).to have_http_status(:unprocessable_entity)
        expect(parsed_body.fetch("errors")).to contain_exactly(
          a_hash_including(
            "status" => "422",
            "source" => {
              "pointer" => "/data/relationships/query/data",
            },
          ),
        )
      end
    end

    context "when limit exceeds the maximum" do
      let(:attributes) { { "limit" => DiscourseDataExplorer::QUERY_RESULT_MAX_LIMIT + 1 } }

      it "points to the limit attribute", :aggregate_failures do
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

    context "when limit is null" do
      let(:attributes) { { "limit" => nil } }

      it "points to the limit attribute", :aggregate_failures do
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

    context "when limit is not an integer" do
      let(:attributes) { { "limit" => "not-a-number" } }

      it "points to the limit attribute", :aggregate_failures do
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

    context "when explain is null" do
      let(:attributes) { { "explain" => nil } }

      it "points to the explain attribute", :aggregate_failures do
        run_query

        expect(response).to have_http_status(:unprocessable_entity)
        expect(parsed_body.fetch("errors")).to contain_exactly(
          a_hash_including(
            "status" => "422",
            "source" => {
              "pointer" => "/data/attributes/explain",
            },
          ),
        )
      end
    end

    context "when params is not an object" do
      let(:attributes) { { "params" => "not-an-object" } }

      it "points to the params attribute", :aggregate_failures do
        run_query

        expect(response).to have_http_status(:unprocessable_entity)
        expect(parsed_body.fetch("errors")).to contain_exactly(
          a_hash_including(
            "status" => "422",
            "source" => {
              "pointer" => "/data/attributes/params",
            },
          ),
        )
      end
    end

    context "when params contains a nested object" do
      let(:attributes) { { "params" => { "value" => { "nested" => 1 } } } }

      it "points to the params attribute", :aggregate_failures do
        run_query

        expect(response).to have_http_status(:unprocessable_entity)
        expect(parsed_body.fetch("errors")).to contain_exactly(
          a_hash_including(
            "status" => "422",
            "source" => {
              "pointer" => "/data/attributes/params",
            },
          ),
        )
      end
    end

    context "when parameter casting fails" do
      let(:attributes) { { "params" => { "value" => "not_an_int" } } }

      it "returns the parameter validation message", :aggregate_failures do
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
        expect(response.body).not_to include("ValidationError")
      end
    end

    context "when query execution hits a database error" do
      fab!(:query) do
        Fabricate(:query, sql: "SELECT missing_secret_column FROM posts", user: admin)
      end

      it "returns the database error detail for an admin", :aggregate_failures do
        run_query

        expect(response).to have_http_status(:unprocessable_entity)
        expect(parsed_body.fetch("errors")).to contain_exactly(
          a_hash_including(
            "status" => "422",
            "title" => "Query execution failed",
            "detail" => a_string_including("missing_secret_column"),
          ),
        )
      end
    end
  end
end
