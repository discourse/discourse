# frozen_string_literal: true

RSpec.describe "JSON:API queries", type: :request do
  fab!(:admin)
  fab!(:analysts) { Fabricate(:group, name: "analysts") }

  let(:base) { "http://test.localhost/api/data-explorer" }
  let(:root) { "http://test.localhost/api" }
  let(:query_parameters) { {} }
  let(:user) { admin }
  let(:parsed_body) { JSON.parse(response.body) }
  let(:headers) { { "HTTP_API_VERSION" => JsonApiKit::Timeline.current.to_s } }

  before do
    SiteSetting.data_explorer_enabled = true
    host! Discourse.current_hostname
    sign_in(user)
  end

  shared_context "with existing queries" do
    fab!(:author) { Fabricate(:user, username: "query_author") }
    fab!(:oldest) do
      Fabricate(
        :query,
        name: "Posts of the week",
        description: "Every post written in the last seven days",
        sql: "SELECT id FROM posts LIMIT 1",
        user: author,
        last_run_at: Time.utc(2026, 8, 1),
      )
    end
    fab!(:middle) do
      Fabricate(
        :query,
        name: "Users who never posted",
        description: "Accounts with no post at all",
        sql: "SELECT id FROM users LIMIT 2",
        user: author,
        last_run_at: Time.utc(2026, 8, 2),
      )
    end
    fab!(:newest) do
      Fabricate(
        :query,
        name: "Topics of a category",
        description: "Every topic filed under one category",
        sql: "SELECT id FROM topics LIMIT 3",
        user: author,
        last_run_at: Time.utc(2026, 8, 3),
      )
    end

    before { [oldest, middle, newest].each { Fabricate(:query_group, query: it, group: analysts) } }
  end

  shared_context "with synchronized default queries" do
    let!(:existing_query) do
      Fabricate(:query, id: -1, name: "Old definition", hidden:, last_run_at: 2.days.ago)
    end
    let(:hidden) { false }
    let(:definition) { DiscourseDataExplorer::Queries.default.fetch("-1") }

    before do
      existing_query.groups = [analysts]
      DiscourseDataExplorer::QueryTag.sync!(query: existing_query, names: ["staff"])
      DiscourseDataExplorer::DefaultQuerySync.execute
    end
  end

  shared_examples "a request only for admins" do
    context "when the user is not an admin" do
      fab!(:visitor, :user)

      let(:user) { visitor }

      it { expect(response).to have_http_status(:forbidden) }

      it "sends the reason" do
        expect(parsed_body["errors"].sole).to eq(
          "status" => "403",
          "title" => "Forbidden",
          "detail" => "You are not allowed to make this request.",
        )
      end
    end
  end

  describe "#create" do
    subject(:create_query) { post "/api/data-explorer/queries", params: document.to_json, headers: }

    let(:headers) { super().merge("CONTENT_TYPE" => JsonApiKit::MediaType::JSON_API) }
    let(:document) { { "data" => primary } }
    let(:primary) do
      { "type" => "queries", "attributes" => attributes, "relationships" => relationships }
    end
    let(:attributes) do
      {
        "name" => "A new report",
        "description" => "A report for the team",
        "sql" => "SELECT 1 AS value",
        "tags" => [" Staff ", "0012", "Staff", "custom"],
      }
    end
    let(:identifier) { { "type" => "groups", "id" => analysts.id.to_s } }
    let(:relationships) { { "groups" => { "data" => [identifier, identifier] } } }
    let(:query) { DiscourseDataExplorer::Query.find(parsed_body.dig("data", "id")) }
    let(:stored_tag_names) { query.tags.map(&:name) }

    before { freeze_time(Time.current.change(usec: 0)) }

    it "creates the query with its tags and group access", :aggregate_failures do
      expect { create_query }.to change(DiscourseDataExplorer::Query, :count).by(1)

      expect(response).to have_http_status(:created)
      expect(JsonApiKit::MediaType.new(response.media_type)).to be_json_api
      expect(query).to have_attributes(
        name: attributes["name"],
        description: attributes["description"],
        sql: attributes["sql"],
        user_id: admin.id,
        hidden: false,
        last_run_at: Time.current,
      )
      expect(query.group_ids).to contain_exactly(analysts.id)
      expect(stored_tag_names).to contain_exactly("0012", "staff")
      expect(parsed_body.dig("data", "type")).to eq("queries")
      expect(parsed_body.dig("data", "attributes", "tags")).to contain_exactly(
        "custom",
        "0012",
        "staff",
      )
      expect(response.headers["Location"]).to eq("#{base}/queries/#{query.id}")
    end

    context "when only a name is supplied" do
      let(:primary) { super().except("relationships") }
      let(:attributes) { super().slice("name") }

      it "uses the creation defaults", :aggregate_failures do
        create_query

        expect(response).to have_http_status(:created)
        expect(query).to have_attributes(sql: "SELECT 1", description: nil, user_id: admin.id)
        expect(query.groups).to be_empty
        expect(query.tags).to be_empty
      end
    end

    context "when description is explicitly null" do
      let(:attributes) { super().merge("description" => nil) }

      it "creates the query with a null description", :aggregate_failures do
        create_query

        expect(response).to have_http_status(:created)
        expect(query.description).to be_nil
      end
    end

    context "when the name is blank" do
      let(:attributes) { super().merge("name" => " ") }

      it "reports the name without creating a query", :aggregate_failures do
        expect { create_query }.not_to change(DiscourseDataExplorer::Query, :count)

        expect(response).to have_http_status(:unprocessable_entity)
        expect(parsed_body["errors"]).to contain_exactly(
          a_hash_including("source" => { "pointer" => "/data/attributes/name" }),
        )
      end
    end

    context "when the user is not an admin" do
      fab!(:visitor, :user)

      let(:user) { visitor }

      it "refuses creation", :aggregate_failures do
        expect { create_query }.not_to change(DiscourseDataExplorer::Query, :count)
        expect(response).to have_http_status(:forbidden)
      end
    end

    # PluginDisabled is currently handled by ApplicationController as a legacy 404 JSON error.
    context "when the plugin is disabled", open_api: false do
      before { SiteSetting.data_explorer_enabled = false }

      it "refuses creation", :aggregate_failures do
        expect { create_query }.not_to change(DiscourseDataExplorer::Query, :count)
        expect(response).to have_http_status(:not_found)
      end
    end

    context "when the client supplies a creator" do
      let(:relationships) do
        super().merge(
          "user" => {
            "data" => {
              "type" => "users",
              "id" => Discourse::SYSTEM_USER_ID.to_s,
            },
          },
        )
      end

      it "rejects the read-only relationship", :aggregate_failures do
        expect { create_query }.not_to change(DiscourseDataExplorer::Query, :count)

        expect(response).to have_http_status(:forbidden)
        expect(parsed_body["errors"]).to contain_exactly(
          a_hash_including("source" => { "pointer" => "/data/relationships/user" }),
        )
      end
    end

    context "when a group does not exist" do
      let(:identifier) { super().merge("id" => Group.maximum(:id).next.to_s) }

      it "returns a not found response" do
        create_query

        expect(response).to have_http_status(:not_found)
      end
    end

    context "when a tag is reserved" do
      let(:attributes) { super().merge("tags" => ["Default"]) }

      it "rejects the tag", :aggregate_failures do
        create_query

        expect(response).to have_http_status(:unprocessable_entity)
        expect(parsed_body["errors"]).to contain_exactly(
          a_hash_including("source" => { "pointer" => "/data/attributes/tags" }),
        )
      end
    end

    context "when the service fails for an unknown reason" do
      before { allow(DiscourseDataExplorer::Query).to receive(:create).and_return(nil) }

      it "returns a server error", :aggregate_failures do
        create_query

        expect(response).to have_http_status(:internal_server_error)
        expect(parsed_body["errors"]).to contain_exactly(a_hash_including("status" => "500"))
      end
    end
  end

  describe "#update" do
    subject(:update_query) do
      patch "/api/data-explorer/queries/#{query.id}", params: document.to_json, headers:
    end

    fab!(:query) { Fabricate(:query, name: "Before", sql: "SELECT 42") }
    fab!(:previous_group, :group)

    let(:headers) { super().merge("CONTENT_TYPE" => JsonApiKit::MediaType::JSON_API) }
    let(:document) { { "data" => primary } }
    let(:primary) do
      {
        "type" => "queries",
        "id" => query.id.to_s,
        "attributes" => attributes,
        "relationships" => relationships,
      }
    end
    let(:attributes) { { "name" => "After" } }
    let(:relationships) do
      { "groups" => { "data" => [{ "type" => "groups", "id" => analysts.id.to_s }] } }
    end
    let(:stored_query) { DiscourseDataExplorer::Query.find_by(id: query.id) }

    before do
      query.groups = [previous_group]
      DiscourseDataExplorer::QueryTag.sync!(query:, names: ["staff"])
    end

    it "updates the query with the supplied fields", :aggregate_failures do
      update_query

      expect(response).to have_http_status(:ok)
      expect(parsed_body.dig("data", "attributes", "name")).to eq("After")
      expect(query.reload).to have_attributes(name: "After", sql: "SELECT 42")
      expect(query.group_ids).to contain_exactly(analysts.id)
      expect(query.tags.pluck(:name)).to contain_exactly("staff")
    end

    context "when the query is a persisted default" do
      let(:stored_definition) do
        { "name" => "Stored report", "description" => "Stored description", "sql" => "SELECT 17" }
      end
      let(:query) { Fabricate(:query, id: -1, **stored_definition.symbolize_keys) }
      let(:attributes) do
        {
          "name" => "",
          "description" => "Submitted description",
          "sql" => nil,
          "tags" => ["Monthly"],
        }
      end

      it "preserves the stored definition", :aggregate_failures do
        update_query

        expect(response).to have_http_status(:ok)
        expect(parsed_body.dig("data", "attributes")).to include(stored_definition)
        expect(stored_query.attributes).to include(stored_definition)
      end

      it "updates group access and tags", :aggregate_failures do
        update_query

        expect(stored_query.groups).to contain_exactly(analysts)
        expect(stored_query.tag_names).to contain_exactly("default", "users", "monthly")
      end
    end
  end

  describe "#destroy" do
    subject(:destroy_query) { delete "/api/data-explorer/queries/#{query.id}", headers: }

    fab!(:query)

    it "hides the query", :aggregate_failures do
      expect { destroy_query }.to change { query.reload.hidden }.to(true)
      expect(response).to have_http_status(:no_content)
    end

    context "when the query is hidden" do
      before { query.update!(hidden: true) }

      it "returns not found" do
        destroy_query

        expect(response).to have_http_status(:not_found)
      end
    end

    context "when the user is not an admin" do
      fab!(:visitor, :user)

      let(:user) { visitor }

      it "returns forbidden" do
        destroy_query

        expect(response).to have_http_status(:forbidden)
      end
    end
  end

  describe "#restore" do
    subject(:restore_query) { post "/api/data-explorer/queries/#{id}/restore", headers: }

    fab!(:query) { Fabricate(:query, hidden: true) }

    let(:id) { query.id }

    it "restores the query" do
      expect { restore_query }.to change { query.reload.hidden }.to(false)
    end

    it "returns the query document", :aggregate_failures do
      restore_query

      expect(response).to have_http_status(:ok)
      expect(parsed_body["data"]).to include(
        "type" => "queries",
        "id" => query.id.to_s,
        "attributes" => a_hash_including("name" => query.name, "sql" => query.sql),
      )
    end

    context "when the query does not exist" do
      let(:id) { DiscourseDataExplorer::Query.maximum(:id).next }

      it "returns not found" do
        restore_query

        expect(response).to have_http_status(:not_found)
      end
    end

    context "when the user is not an admin" do
      fab!(:visitor, :user)

      let(:user) { visitor }

      it "returns forbidden" do
        restore_query

        expect(response).to have_http_status(:forbidden)
      end
    end
  end

  describe "GET /index" do
    include_context "with existing queries"

    let(:path) { "/api/data-explorer/queries" }
    let(:data) do
      [newest, middle, oldest].map do |query|
        {
          "type" => "queries",
          "id" => query.id.to_s,
          "attributes" => {
            "name" => query.name,
            "description" => query.description,
            "sql" => query.sql,
            "paramInfo" => [],
            "isDefault" => false,
            "createdAt" => query.created_at.as_json,
            "lastRunAt" => query.last_run_at.as_json,
            "tags" => ["custom"],
            "automaticTags" => ["custom"],
            "dashboardMountable" => true,
            "dashboardMounted" => false,
          },
          "links" => {
            "self" => "#{base}/queries/#{query.id}",
          },
        }
      end
    end
    let(:links) do
      {
        "self" => {
          "href" => "#{base}/queries",
          "type" => JsonApiKit::Pagination::Profile::MEDIA_TYPE,
        },
        "prev" => nil,
        "next" => nil,
      }
    end

    context "when queries are custom" do
      before { get(path, headers:, params: query_parameters) }

      it_behaves_like "a request only for admins"

      it "sends the first page of queries" do
        expect(parsed_body).to eq("data" => data, "included" => [], "links" => links)
      end

      context "when the request filters by a word in the name" do
        let(:query_parameters) { { filter: { search: "NEVER POSTED" } } }

        it "sends the queries that match, whatever the case" do
          expect(parsed_body["data"].map { it["attributes"]["name"] }).to eq(
            ["Users who never posted"],
          )
        end
      end

      context "when the request filters by a word in the description" do
        let(:query_parameters) { { filter: { search: "seven days" } } }

        it "sends the queries that match" do
          expect(parsed_body["data"].map { it["attributes"]["name"] }).to eq(["Posts of the week"])
        end
      end

      context "when the filter value holds a wildcard character" do
        let(:query_parameters) { { filter: { search: "%" } } }

        it "reads it as a plain character" do
          expect(parsed_body["data"]).to be_empty
        end
      end

      context "when the request includes the author and the groups" do
        let(:query_parameters) { { include: "user,groups" } }

        it "sends every related record under its own namespace" do
          expect(parsed_body["included"]).to contain_exactly(
            {
              "type" => "users",
              "id" => author.id.to_s,
              "attributes" => {
                "username" => "query_author",
                "avatarTemplate" => author.avatar_template,
              },
              "links" => {
                "self" => "#{root}/users/#{author.id}",
              },
            },
            {
              "type" => "groups",
              "id" => analysts.id.to_s,
              "attributes" => {
                "name" => "analysts",
              },
              "links" => {
                "self" => "#{root}/groups/#{analysts.id}",
              },
            },
          )
        end
      end
    end

    context "when the request filters by tags" do
      fab!(:monthly_query, :query)

      let(:query_parameters) { super().merge(filter: { tag: %w[staff monthly] }) }
      let(:query_ids) { parsed_body.fetch("data").map { it.fetch("id").to_i } }
      let(:second_page) { JSON.parse(response.body) }
      let(:second_page_ids) { second_page.fetch("data").map { it.fetch("id").to_i } }

      before do
        DiscourseDataExplorer::QueryTag.sync!(query: oldest, names: %w[staff monthly])
        DiscourseDataExplorer::QueryTag.sync!(query: newest, names: %w[staff monthly])
        DiscourseDataExplorer::QueryTag.sync!(query: middle, names: %w[staff])
        DiscourseDataExplorer::QueryTag.sync!(query: monthly_query, names: %w[monthly])
        get(path, headers:, params: query_parameters)
      end

      it "returns queries that match every selected tag" do
        expect(query_ids).to contain_exactly(oldest.id, newest.id)
      end

      context "when the request supplies one tag as a string" do
        let(:query_parameters) { super().merge(filter: { tag: "staff" }) }

        it "returns queries with that tag" do
          expect(query_ids).to contain_exactly(oldest.id, middle.id, newest.id)
        end
      end

      context "when tag names contain whitespace, duplicates, or different casing" do
        let(:query_parameters) do
          super().merge(filter: { tag: [" STAFF ", "", "Monthly", "staff"] })
        end

        it "matches the normalized tags" do
          expect(query_ids).to contain_exactly(oldest.id, newest.id)
        end
      end

      context "when a selected tag does not exist" do
        let(:query_parameters) { super().merge(filter: { tag: %w[staff unknown] }) }

        it "returns no queries" do
          expect(query_ids).to be_empty
        end
      end

      context "when the results span multiple pages" do
        let(:query_parameters) { super().merge(page: { size: 1, itemCursors: true }) }

        it "preserves every tag in the next page request", :aggregate_failures do
          expect(query_ids).to eq([newest.id])
          expect(parsed_body.dig("data", 0, "meta", "page", "cursor")).to be_present

          get(parsed_body.fetch("links").fetch("next"), headers:)

          expect(second_page_ids).to eq([oldest.id])
          expect(second_page.dig("links", "next")).to be_nil
        end
      end
    end

    context "when queries have dashboard reports" do
      let!(:default_query) { DiscourseDataExplorer::Query.find(-1).tap(&:save!) }
      let(:query_parameters) do
        super().merge(sort: "name", fields: { queries: "name,dashboardMounted" })
      end
      let(:sql_queries) { [] }
      let(:dashboard_queries) { sql_queries.grep(/FROM "admin_dashboard_reports"/) }
      let(:dashboard_status) do
        parsed_body
          .fetch("data")
          .to_h { [it.fetch("id"), it.fetch("attributes").fetch("dashboardMounted")] }
      end
      let(:expected_status) do
        { oldest.id.to_s => true, middle.id.to_s => false, newest.id.to_s => false, "-1" => true }
      end

      before do
        [oldest, default_query].each do |query|
          Fabricate(
            :admin_dashboard_report,
            source: "data_explorer_query",
            identifier: query.id.to_s,
          )
        end
        sql_queries.concat(track_sql_queries { get(path, headers:, params: query_parameters) })
      end

      it "returns dashboard status for default and custom queries" do
        expect(dashboard_status).to eq(expected_status)
      end

      it "loads dashboard reports in one query" do
        expect(dashboard_queries.size).to eq(1)
      end

      context "when the request sorts by the author" do
        let(:query_parameters) { super().merge(sort: "user.username") }

        it "loads dashboard reports in one query", :aggregate_failures do
          expect(dashboard_status).to eq(expected_status)
          expect(dashboard_queries.size).to eq(1)
        end
      end

      context "when the request sorts by nullable run timestamps" do
        let(:query_parameters) { super().merge(sort: "-lastRunAt") }

        it "loads dashboard reports in at most two queries", :aggregate_failures do
          expect(dashboard_status).to eq(expected_status)
          expect(dashboard_queries.size).to be <= 2
        end
      end

      context "when the fieldset omits dashboard status" do
        let(:query_parameters) { super().merge(fields: { queries: "name" }) }
        let(:attribute_names) { parsed_body.fetch("data").map { it.fetch("attributes").keys } }

        it "omits dashboard status without loading reports", :aggregate_failures do
          expect(attribute_names).to all(eq(["name"]))
          expect(dashboard_queries).to be_empty
        end
      end
    end

    context "when default queries are synchronized" do
      include_context "with synchronized default queries"

      let(:query_parameters) { super().merge(sort: "name") }
      let(:query_ids) { DiscourseDataExplorer::Query.where(hidden: false).order(:name).pluck(:id) }
      let(:first_page) { JSON.parse(response.body) }
      let(:second_page) { JSON.parse(response.body) }
      let(:first_page_ids) { first_page.fetch("data").map { it["id"].to_i } }
      let(:second_page_ids) { second_page.fetch("data").map { it["id"].to_i } }

      before { get(path, headers:, params: query_parameters) }

      it "paginates default and custom queries together", :aggregate_failures do
        expect(first_page_ids.size).to eq(50)

        get(first_page.fetch("links").fetch("next"), headers:)

        expect(first_page_ids + second_page_ids).to eq(query_ids)
        expect(second_page.dig("links", "next")).to be_nil
      end

      context "when the request filters by automatic and manual tags" do
        let(:query_parameters) { super().merge(filter: { tag: %w[default staff] }) }

        it "returns the matching default query" do
          expect(first_page_ids).to contain_exactly(existing_query.id)
        end
      end

      context "when a default query is hidden" do
        let(:hidden) { true }

        it "excludes the query from the list" do
          expect(first_page_ids).not_to include(existing_query.id)
        end
      end
    end
  end

  describe "GET /show" do
    include_context "with existing queries"

    let(:path) { "/api/data-explorer/queries/#{middle.id}" }

    context "when the request includes a cached result" do
      subject(:cached_result) { parsed_body.fetch("included").sole }

      let!(:query) do
        Fabricate(
          :query,
          sql: "-- [params]\n-- int :limit = 10\n\nSELECT :limit AS value",
          user: admin,
          hidden:,
        )
      end
      let(:path) { "/api/data-explorer/queries/#{query.id}" }
      let(:hidden) { false }
      let(:cache_user) { admin }
      let(:execution_params) { { "limit" => "5" } }
      let(:filter_value) { execution_params.to_json }
      let(:query_parameters) do
        { include: "cachedResult", filter: { "cachedResult.params" => filter_value } }
      end

      before do
        DiscourseDataExplorer::QueryRunner.run(query, { "limit" => "5" }, current_user: cache_user)
        DiscourseDataExplorer::QueryRunner.run(query, { "limit" => "10" }, current_user: cache_user)
        get(path, headers:, params: query_parameters)
      end

      after { DiscourseDataExplorer::QueryRunner.invalidate(query.id) }

      it "includes the selected cached result", :aggregate_failures do
        expect(response).to have_http_status(:ok)
        expect(cached_result).to include(
          "type" => "cachedResults",
          "attributes" =>
            a_hash_including("columns" => ["value"], "rows" => [[5]], "params" => execution_params),
        )
        expect(parsed_body.dig("data", "relationships", "cachedResult", "data")).to eq(
          cached_result.slice("type", "id"),
        )
      end

      it "serves the included result at its self link" do
        get(cached_result.dig("links", "self"), headers:)

        expect(JSON.parse(response.body).fetch("data")).to eq(cached_result)
      end

      it "serves the selected result at the related link" do
        get(parsed_body.dig("data", "relationships", "cachedResult", "links", "related"), headers:)

        expect(JSON.parse(response.body).fetch("data")).to eq(cached_result)
      end

      it "serves the selected identifier at the relationship link" do
        get(parsed_body.dig("data", "relationships", "cachedResult", "links", "self"), headers:)

        expect(JSON.parse(response.body).fetch("data")).to eq(cached_result.slice("type", "id"))
      end

      context "when execution parameters are omitted" do
        let(:query_parameters) { super().except(:filter) }

        it "includes the result for the default parameters" do
          expect(cached_result.dig("attributes", "rows")).to eq([[10]])
        end
      end

      context "when the query fieldset omits SQL" do
        let(:query_parameters) { super().merge(fields: { queries: "name,cachedResult" }) }

        it "includes the selected result without exposing SQL", :aggregate_failures do
          expect(response).to have_http_status(:ok)
          expect(parsed_body.dig("data", "attributes")).to eq("name" => query.name)
          expect(cached_result.dig("attributes", "rows")).to eq([[5]])
        end
      end

      context "when another user follows the cached result's self link" do
        fab!(:visitor, :user)

        before do
          cached_result
          sign_in(visitor)
          get(cached_result.dig("links", "self"), headers:)
        end

        it { expect(response).to have_http_status(:forbidden) }
      end

      context "when the stored cache entry is invalid" do
        let(:cache_key) do
          DiscourseDataExplorer::QueryResultCache::Key.parse(cached_result.fetch("id"))
        end

        before do
          Discourse.redis.set(cache_key.to_s, cached_json)
          get(cached_result.dig("links", "self"), headers:)
        end

        context "when the JSON is malformed" do
          let(:cached_json) { "not-json" }

          it { expect(response).to have_http_status(:not_found) }
        end

        context "when the JSON contains null" do
          let(:cached_json) { "null" }

          it { expect(response).to have_http_status(:not_found) }
        end
      end

      context "when the selected parameters have no cached result" do
        let(:execution_params) { super().merge("limit" => "20") }

        it "keeps the query without a cached result", :aggregate_failures do
          expect(parsed_body.fetch("data")).to include(
            "id" => query.id.to_s,
            "relationships" => a_hash_including("cachedResult" => a_hash_including("data" => nil)),
          )
          expect(parsed_body.fetch("included")).to be_empty
        end

        it "returns null at the related link" do
          get(
            parsed_body.dig("data", "relationships", "cachedResult", "links", "related"),
            headers:,
          )

          expect(JSON.parse(response.body).fetch("data")).to be_nil
        end

        it "returns null at the relationship link" do
          get(parsed_body.dig("data", "relationships", "cachedResult", "links", "self"), headers:)

          expect(JSON.parse(response.body).fetch("data")).to be_nil
        end
      end

      context "when the execution parameters contain malformed JSON" do
        let(:filter_value) { "not-json" }

        it "returns empty cached-result linkage" do
          expect(parsed_body.dig("data", "relationships", "cachedResult")).to include("data" => nil)
        end
      end

      context "when the query is hidden" do
        let(:hidden) { true }

        it { expect(response).to have_http_status(:not_found) }
      end

      context "when the result belongs to another visibility scope" do
        fab!(:reader, :user)

        let(:cache_user) { reader }

        it "returns empty cached-result linkage" do
          expect(parsed_body.dig("data", "relationships", "cachedResult")).to include("data" => nil)
        end
      end

      context "when the cached result contains a SQL null cell" do
        let!(:query) do
          Fabricate(:query, sql: "SELECT 10 AS value, NULL AS empty_cell", user: admin)
        end
        let(:execution_params) { {} }
        let(:query_parameters) { { include: "cachedResult" } }

        before do
          DiscourseDataExplorer::QueryRunner.run(query, {}, current_user: admin)
          get(path, headers:, params: query_parameters)
        end

        it "returns null in the cached result rows" do
          expect(cached_result.dig("attributes", "rows")).to eq([[10, nil]])
        end
      end
    end

    context "when nullable attributes are nil" do
      let(:query) { Fabricate(:query, description: nil, last_run_at: nil, user: admin) }
      let(:path) { "/api/data-explorer/queries/#{query.id}" }

      before { get(path, headers:) }

      it "returns null for the nullable attributes" do
        expect(parsed_body.dig("data", "attributes")).to include(
          "description" => nil,
          "lastRunAt" => nil,
        )
      end
    end

    context "when queries are custom" do
      before { get(path, headers:, params: query_parameters) }

      it_behaves_like "a request only for admins"

      it "sends one query" do
        expect(parsed_body).to eq(
          "data" => {
            "type" => "queries",
            "id" => middle.id.to_s,
            "attributes" => {
              "name" => middle.name,
              "description" => middle.description,
              "sql" => middle.sql,
              "paramInfo" => [],
              "isDefault" => false,
              "createdAt" => middle.created_at.as_json,
              "lastRunAt" => middle.last_run_at.as_json,
              "tags" => ["custom"],
              "automaticTags" => ["custom"],
              "dashboardMountable" => true,
              "dashboardMounted" => false,
            },
            "links" => {
              "self" => "#{base}/queries/#{middle.id}",
            },
          },
          "included" => [],
          "links" => {
            "self" => {
              "href" => "#{base}/queries/#{middle.id}",
              "type" => JsonApiKit::Pagination::Profile::MEDIA_TYPE,
            },
          },
        )
      end

      context "when the query is hidden" do
        fab!(:secret) { Fabricate(:query, name: "Hidden from the listing", hidden: true) }

        let(:path) { "/api/data-explorer/queries/#{secret.id}" }

        it { expect(response).to have_http_status(:not_found) }
      end
    end

    context "when a dashboard report has the query's identifier" do
      let(:report_source) { "data_explorer_query" }
      let!(:dashboard_report) do
        Fabricate(:admin_dashboard_report, source: report_source, identifier: middle.id.to_s)
      end

      before { get(path, headers:, params: query_parameters) }

      it "reports the query as mounted" do
        expect(parsed_body.dig("data", "attributes").fetch("dashboardMounted")).to be(true)
      end

      context "when the report belongs to another source" do
        let(:report_source) { "core_report" }

        it "reports the query as unmounted" do
          expect(parsed_body.dig("data", "attributes").fetch("dashboardMounted")).to be(false)
        end
      end
    end

    context "when the query has required parameters" do
      let!(:query) { Fabricate(:query, sql:) }
      let(:sql) { "-- [params]\n-- int :topic_id\nSELECT :topic_id AS value" }
      let(:path) { "/api/data-explorer/queries/#{query.id}" }

      before { get(path, headers:, params: query_parameters) }

      it "reports that the query cannot be mounted" do
        expect(parsed_body.dig("data", "attributes").fetch("dashboardMountable")).to be(false)
      end

      context "when the dashboard supplies the required parameters" do
        let(:sql) do
          "-- [params]\n-- date :start_date\n-- date :end_date\nSELECT :start_date, :end_date"
        end

        it "reports that the query can be mounted" do
          expect(parsed_body.dig("data", "attributes").fetch("dashboardMountable")).to be(true)
        end
      end
    end

    context "when default queries are synchronized" do
      include_context "with synchronized default queries"

      let(:path) { "/api/data-explorer/queries/#{existing_query.id}" }

      before { get(path, headers:, params: query_parameters) }

      it "serves the current default definition" do
        expect(parsed_body.fetch("data")).to include(
          "id" => existing_query.id.to_s,
          "attributes" =>
            a_hash_including(
              "name" => definition.fetch("name"),
              "sql" => definition.fetch("sql"),
              "isDefault" => true,
              "tags" => %w[default users staff],
              "automaticTags" => %w[default users],
            ),
        )
      end

      context "when a default query is hidden" do
        let(:hidden) { true }

        it "returns not found for the query" do
          expect(response).to have_http_status(:not_found)
        end
      end
    end
  end
end
