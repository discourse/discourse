# frozen_string_literal: true

RSpec.describe DiscourseDataExplorer::QueryController do
  def response_json
    response.parsed_body
  end

  before { SiteSetting.data_explorer_enabled = true }

  def make_query(sql, opts = {}, group_ids = [])
    query =
      DiscourseDataExplorer::Query.create!(
        name: opts[:name] || "Query number",
        description: "A description for query number",
        sql: sql,
        hidden: opts[:hidden] || false,
      )
    DiscourseDataExplorer::QueryTag.sync!(query:, names: opts[:tags]) if opts[:tags]
    group_ids.each { |group_id| query.query_groups.create!(group_id: group_id) }
    query
  end

  def run_query(id, params = {}, explain = false)
    params = params.transform_values(&:to_s)
    post "/admin/plugins/discourse-data-explorer/queries/#{id}/run.json",
         params: {
           params: params.to_json,
           explain: explain,
         }
  end

  shared_context "with synchronized default queries" do
    fab!(:group)

    let!(:existing_query) do
      Fabricate(:query, id: -1, name: "Old definition", hidden:, last_run_at: 2.days.ago)
    end
    let(:hidden) { false }
    let(:definition) { DiscourseDataExplorer::Queries.default.fetch("-1") }

    before do
      existing_query.groups = [group]
      DiscourseDataExplorer::QueryTag.sync!(query: existing_query, names: ["staff"])
      DiscourseDataExplorer::DefaultQuerySync.execute
    end
  end

  describe "#index" do
    fab!(:admin)

    before { sign_in(admin) }

    def all_listed_queries
      queries = []
      loop do
        expect(response.status).to eq(200)
        page_queries = response_json.fetch("queries")
        expect(queries.pluck("id") & page_queries.pluck("id")).to be_empty
        queries.concat(page_queries)

        next_page = response_json["load_more_queries"]
        break unless next_page

        expect(page_queries).not_to be_empty
        get next_page
      end
      queries
    end

    context "when default queries are synchronized" do
      include_context "with synchronized default queries"

      fab!(:custom_queries) { Fabricate.times(4, :query) }

      let(:query_parameters) { { order: "name", ascending: "true" } }
      let(:query_ids) { DiscourseDataExplorer::Query.where(hidden: false).order(:name).pluck(:id) }
      let(:first_page) { response_json }
      let(:second_page) { response_json }
      let(:first_page_ids) { first_page.fetch("queries").map { it["id"] } }
      let(:second_page_ids) { second_page.fetch("queries").map { it["id"] } }

      before { get "/admin/plugins/discourse-data-explorer/queries.json", params: query_parameters }

      it "paginates default and custom queries together", :aggregate_failures do
        expect(first_page_ids.size).to eq(50)
        expect(first_page.fetch("total_rows_queries")).to eq(query_ids.size)

        get first_page.fetch("load_more_queries")

        expect(first_page_ids + second_page_ids).to eq(query_ids)
        expect(second_page).not_to have_key("load_more_queries")
      end

      context "when the request filters by automatic and local tags" do
        let(:query_parameters) { super().merge(tags: "default,staff") }

        it "returns the matching default query" do
          expect(first_page_ids).to contain_exactly(existing_query.id)
        end
      end

      context "when queries use the default order" do
        let(:query_parameters) { super().except(:order, :ascending) }
        let(:query_ids) do
          DiscourseDataExplorer::Query.order(last_run_at: :desc, id: :asc).pluck(:id)
        end

        it "paginates queries with the same last run time" do
          get first_page.fetch("load_more_queries")

          expect(first_page_ids + second_page_ids).to eq(query_ids)
        end
      end

      context "when a default query is hidden" do
        let(:hidden) { true }

        it "excludes the query from the list" do
          expect(first_page_ids).not_to include(existing_query.id)
        end
      end
    end

    it "behaves nicely with no user created queries" do
      DiscourseDataExplorer::Query.destroy_all
      get "/admin/plugins/discourse-data-explorer/queries.json"
      expect(response.status).to eq(200)
      expect(all_listed_queries.size).to eq(DiscourseDataExplorer::Queries.default.count)
    end

    it "shows all available queries sorted by name when requested" do
      DiscourseDataExplorer::Query.destroy_all
      query_b = make_query("SELECT 1 as value", name: "B")
      query_a = make_query("SELECT 1 as value", name: "A")
      get "/admin/plugins/discourse-data-explorer/queries.json",
          params: {
            order: "name",
            ascending: "true",
          }
      expected_count = DiscourseDataExplorer::Queries.default.count + 2
      expect(response_json["total_rows_queries"]).to eq(expected_count)
      queries = all_listed_queries
      expect(queries.length).to eq(expected_count)
      expect(queries.pluck("id") & [query_a.id, query_b.id]).to eq([query_a.id, query_b.id])
    end

    it "includes the query creator" do
      DiscourseDataExplorer::Query.destroy_all
      query = make_query("SELECT 1 as value")
      query.update!(user: admin)

      get "/admin/plugins/discourse-data-explorer/queries.json"

      serialized = all_listed_queries.find { |candidate| candidate["id"] == query.id }
      expect(serialized).to include(
        "user" =>
          include(
            "id" => admin.id,
            "username" => admin.username,
            "avatar_template" => admin.avatar_template,
          ),
      )
    end

    it "doesn't show hidden/deleted queries" do
      DiscourseDataExplorer::Query.destroy_all
      visible_query = make_query("SELECT 1 as value", name: "A", hidden: false)
      make_query("SELECT 1 as value", name: "B", hidden: true)
      make_query("SELECT 1 as value", name: "C", hidden: true)
      get "/admin/plugins/discourse-data-explorer/queries.json"

      default_ids = DiscourseDataExplorer::Queries.default.keys.map(&:to_i)
      expect(all_listed_queries.pluck("id")).to contain_exactly(*default_ids, visible_query.id)
    end

    it "merges default query data with persisted last_run_at and groups" do
      freeze_time

      post "/admin/plugins/discourse-data-explorer/queries/-1/run.json"
      expect(response.status).to eq(200)

      # Run persists the default query in the local DB; update it to assert index merges it
      group = Fabricate(:group)
      persisted = DiscourseDataExplorer::Query.find_by(id: -1)
      persisted.update!(last_run_at: 3.days.ago, groups: [group])

      get "/admin/plugins/discourse-data-explorer/queries.json"
      expect(response.status).to eq(200)

      queries = all_listed_queries
      expect(queries.size).to eq(DiscourseDataExplorer::Queries.default.count)
      default_in_response = queries.find { |query| query["id"] == -1 }
      expect(default_in_response).to be_present
      expect(Time.parse(default_in_response["last_run_at"])).to eq_time(3.days.ago)
      expect(default_in_response["group_ids"]).to eq([group.id])
    end

    it "doesn't show double-ups of default queries" do
      post "/admin/plugins/discourse-data-explorer/queries/-1/run.json"
      expect(response.status).to eq(200)

      get "/admin/plugins/discourse-data-explorer/queries.json"
      expect(response.status).to eq(200)
      expect(all_listed_queries.size).to eq(DiscourseDataExplorer::Queries.default.count)
    end

    it "filters by tag and applies text search within the active tag" do
      DiscourseDataExplorer::Query.destroy_all
      make_query("SELECT 1", name: "Monthly staff report", tags: ["Staff"])
      make_query("SELECT 2", name: "Daily staff report", tags: %w[Staff Daily])
      make_query("SELECT 3", name: "Monthly member report", tags: ["Members"])

      get "/admin/plugins/discourse-data-explorer/queries.json",
          params: {
            tag: "Staff",
            filter: "monthly",
          }

      expect(response.status).to eq(200)
      expect(response_json["queries"].map { |query| query["name"] }).to eq(["Monthly staff report"])
      expect(response_json["extras"]["tags"]).to include(
        "custom",
        "daily",
        "default",
        "members",
        "staff",
      )
    end

    it "matches every selected tag" do
      DiscourseDataExplorer::Query.destroy_all
      make_query("SELECT 1", name: "Shared report", tags: %w[Staff Daily])
      make_query("SELECT 2", name: "Staff report", tags: ["Staff"])
      make_query("SELECT 3", name: "Daily report", tags: ["Daily"])

      get "/admin/plugins/discourse-data-explorer/queries.json", params: { tags: "staff,daily" }

      expect(response.status).to eq(200)
      expect(response_json["queries"].map { |query| query["name"] }).to eq(["Shared report"])
    end

    it "matches a persisted default query by its virtual and additional tags" do
      DiscourseDataExplorer::Query.destroy_all
      query = DiscourseDataExplorer::Query.find(-1)
      query.save!
      DiscourseDataExplorer::QueryTag.sync!(query:, names: ["Staff"])

      get "/admin/plugins/discourse-data-explorer/queries.json", params: { tags: "default,staff" }

      expect(response.status).to eq(200)
      expect(response_json["queries"].map { |result| result["id"] }).to eq([query.id])
    end

    it "returns the default tag for bundled queries" do
      DiscourseDataExplorer::Query.destroy_all

      get "/admin/plugins/discourse-data-explorer/queries.json", params: { tag: "default" }

      expect(response.status).to eq(200)
      expect(response_json["queries"]).to be_present
      expect(response_json["queries"].map { |query| query["tags"] }).to all(include("default"))
    end

    it "filters user-created queries by the custom tag" do
      DiscourseDataExplorer::Query.destroy_all
      DiscourseDataExplorer::Query.find(-1).save!
      user_query = make_query("SELECT 1")

      get "/admin/plugins/discourse-data-explorer/queries.json", params: { tag: "custom" }

      expect(response.status).to eq(200)
      expect(response_json["queries"].map { |query| query["id"] }).to eq([user_query.id])
      expect(response_json["queries"].first["tags"]).to eq(["custom"])
    end

    it "filters bundled queries by their automatic tags, persisted or not" do
      DiscourseDataExplorer::Query.destroy_all
      DiscourseDataExplorer::Query.find(-20).save!

      get "/admin/plugins/discourse-data-explorer/queries.json", params: { tag: "traffic" }

      expect(response.status).to eq(200)
      expect(response_json["queries"].map { |query| query["id"] }).to contain_exactly(
        -20,
        -42,
        -43,
        -44,
      )
      expect(response_json["queries"].map { |query| query["tags"] }).to all(eq(%w[default traffic]))
    end

    context "with the legacy route" do
      it "redirects GET /admin/plugins/explorer/queries to /admin/plugins/discourse-data-explorer/queries" do
        get "/admin/plugins/explorer/queries"
        expect(response).to redirect_to("/admin/plugins/discourse-data-explorer/queries")
      end
    end
  end

  describe "#schema" do
    fab!(:admin)

    before { sign_in(admin) }

    context "with the legacy route" do
      it "serves GET /admin/plugins/explorer/schema.json" do
        get "/admin/plugins/explorer/schema.json"
        expect(response.status).to eq(200)
        expect(response.parsed_body).to be_a(Hash)
        expect(response.parsed_body.keys).to include("posts")
      end
    end
  end

  describe "#groups" do
    fab!(:admin)

    before { sign_in(admin) }

    context "with the legacy route" do
      it "serves GET /admin/plugins/explorer/groups.json" do
        group = Fabricate(:group, full_name: "Data team")

        get "/admin/plugins/explorer/groups.json"

        expect(response.status).to eq(200)
        expect(response.parsed_body).to include(
          { "id" => group.id, "name" => group.name, "full_name" => "Data team" },
        )
      end
    end
  end

  describe "#tags" do
    fab!(:admin)

    before { sign_in(admin) }

    it "returns tags from visible queries and bundled defaults" do
      make_query("SELECT 1", tags: %w[Staff Monthly])
      make_query("SELECT 2", tags: ["Hidden"], hidden: true)

      get "/admin/plugins/discourse-data-explorer/queries/tags.json"

      expect(response.status).to eq(200)
      expect(response_json).to include("custom", "default", "monthly", "staff", "traffic")
      expect(response_json).not_to include("hidden")
      expect(response_json).to eq(response_json.sort)
    end
  end

  describe "#create" do
    fab!(:admin)

    before { sign_in(admin) }

    context "with the current route" do
      subject(:create_query) do
        post "/admin/plugins/discourse-data-explorer/queries.json", params: request_parameters
      end

      fab!(:group)

      let(:query_parameters) do
        {
          name: "My query",
          description: "A description",
          sql: "SELECT 1",
          group_ids: [group.id, group.id],
          tags: [" Staff ", "0012", "Staff", "custom"],
        }
      end
      let(:request_parameters) { { query: query_parameters } }
      let(:query) { DiscourseDataExplorer::Query.find(response_json.dig("query", "id")) }

      before { freeze_time(Time.current.change(usec: 0)) }

      it "creates the query with its tags and group access", :aggregate_failures do
        expect { create_query }.to change(DiscourseDataExplorer::Query, :count).by(1)

        expect(response).to have_http_status(:ok)
        expect(response_json.dig("query", "group_ids")).to contain_exactly(group.id)
        expect(response_json.dig("query", "tags")).to contain_exactly("custom", "0012", "staff")
        expect(query).to have_attributes(user_id: admin.id, last_run_at: Time.current)
      end

      context "when only a name is supplied" do
        let(:query_parameters) { super().slice(:name) }

        it "uses the creation defaults", :aggregate_failures do
          create_query

          expect(response).to have_http_status(:ok)
          expect(query).to have_attributes(sql: "SELECT 1", description: nil, user_id: admin.id)
          expect(response_json.dig("query", "group_ids")).to be_empty
        end
      end

      context "when fields appear outside the query object" do
        let(:query_parameters) { super().slice(:name) }
        let(:request_parameters) do
          super().merge(sql: "SELECT 99", description: "Ignore this", group_ids: [group.id])
        end

        it "ignores the outer fields", :aggregate_failures do
          create_query

          expect(response).to have_http_status(:ok)
          expect(query).to have_attributes(sql: "SELECT 1", description: nil)
          expect(query.groups).to be_empty
        end
      end

      context "when the name is omitted" do
        let(:query_parameters) { super().except(:name) }

        it "returns a bad request response", :aggregate_failures do
          expect { create_query }.not_to change(DiscourseDataExplorer::Query, :count)
          expect(response).to have_http_status(:bad_request)
        end
      end

      context "when a group does not exist" do
        let(:query_parameters) { super().merge(group_ids: [Group.maximum(:id).next]) }

        it "returns a not found response" do
          create_query

          expect(response).to have_http_status(:not_found)
        end
      end

      context "when a tag is reserved" do
        let(:query_parameters) { super().merge(tags: ["Default"]) }

        it "rejects the tag" do
          create_query

          expect(response).to have_http_status(:unprocessable_entity)
        end
      end

      context "when the service fails for an unknown reason" do
        before { allow(DiscourseDataExplorer::Query).to receive(:create).and_return(nil) }

        it "returns a failure response", :aggregate_failures do
          create_query

          expect(response).to have_http_status(:unprocessable_entity)
          expect(response_json).to eq("failed" => "FAILED")
        end
      end
    end

    context "with the legacy route" do
      it "serves POST /admin/plugins/explorer/queries.json" do
        post "/admin/plugins/explorer/queries.json",
             params: {
               query: {
                 name: "Legacy route test",
                 description: "Testing legacy route",
                 sql: "SELECT 1",
               },
             }
        expect(response.status).to eq(200)
        expect(response.parsed_body["query"]["name"]).to eq("Legacy route test")
      end
    end
  end

  describe "#update" do
    fab!(:admin)

    before { sign_in(admin) }

    context "with the current route" do
      subject(:update_query) do
        put "/admin/plugins/discourse-data-explorer/queries/#{query_id}.json", **request_options
      end

      fab!(:other_user, :user)
      fab!(:target_group) { Fabricate(:group, users: [other_user]) }
      fab!(:query) { Fabricate(:query, user: admin) }

      let(:query_id) { query.id }
      let(:query_parameters) { { tags: %w[Staff Monthly] } }
      let(:request_parameters) { { query: query_parameters } }
      let(:request_options) { { params: request_parameters } }

      before do
        query.groups = [target_group]
        DiscourseDataExplorer::QueryTag.sync!(query:, names: ["Staff"])
      end

      it "updates tags without changing omitted group access", :aggregate_failures do
        update_query

        expect(response).to have_http_status(:ok)
        expect(query.reload.tag_names).to eq(%w[custom monthly staff])
        expect(query.group_ids).to contain_exactly(target_group.id)
      end

      context "when the query is hidden" do
        fab!(:query) { Fabricate(:query, user: admin, hidden: true) }

        let(:query_parameters) { { name: "Restored", hidden: true } }

        it "restores the query", :aggregate_failures do
          update_query

          expect(response).to have_http_status(:ok)
          expect(response_json.fetch("query")).to include(
            "id" => query.id,
            "name" => "Restored",
            "hidden" => false,
          )
          expect(query.reload).not_to be_hidden
        end
      end

      context "when fields appear outside the query object" do
        fab!(:other_query, :query)

        let(:query_parameters) { { id: other_query.id, name: "Renamed", user_id: other_user.id } }
        let(:request_parameters) { super().merge(sql: "SELECT 99", id: other_query.id) }

        it "ignores the outer and read-only fields", :aggregate_failures do
          update_query

          expect(response).to have_http_status(:ok)
          expect(response_json.fetch("query")).to include(
            "id" => query.id,
            "name" => "Renamed",
            "sql" => query.sql,
            "user_id" => admin.id,
          )
        end
      end

      context "when the query does not exist" do
        let(:query_id) { 999_999 }
        let(:query_parameters) { { name: "Missing" } }

        it "returns not found" do
          update_query

          expect(response).to have_http_status(:not_found)
        end
      end

      context "without a query object" do
        let(:request_parameters) { { name: "Ignored" } }

        it "returns a bad request" do
          update_query

          expect(response).to have_http_status(:bad_request)
        end
      end

      context "when the name is blank" do
        let(:query_parameters) { { name: "" } }

        it "returns the validation error", :aggregate_failures do
          update_query

          expect(response).to have_http_status(:unprocessable_entity)
          expect(response.parsed_body).to eq(
            "errors" => ["Name can't be blank"],
            "error_type" => "record_invalid",
          )
        end
      end

      context "when tags are cleared" do
        let(:query_parameters) { { tags_present: true } }

        it "removes the additional tags without changing group access", :aggregate_failures do
          update_query

          expect(response).to have_http_status(:ok)
          expect(response_json.dig("query", "tags")).to eq(["custom"])
          expect(query.reload.tags).to be_empty
          expect(query.group_ids).to contain_exactly(target_group.id)
        end
      end

      context "when group access is cleared" do
        let(:query_parameters) { { group_ids_present: false } }
        let(:request_options) { super().merge(as: :json) }

        it "removes group access", :aggregate_failures do
          update_query

          expect(response).to have_http_status(:ok)
          expect(response_json.dig("query", "group_ids")).to be_empty
          expect(query.reload.groups).to be_empty
        end
      end

      context "when the query is a persisted default" do
        let(:stored_definition) do
          { "name" => "Stored report", "description" => "Stored description", "sql" => "SELECT 17" }
        end
        let(:query) { Fabricate(:query, id: -1, **stored_definition.symbolize_keys) }
        let(:stored_query) { DiscourseDataExplorer::Query.find_by(id: query.id) }
        let(:query_parameters) do
          {
            name: "Submitted report",
            description: "Submitted description",
            sql: "SELECT 99",
            tags: ["Staff"],
            group_ids: target_group.id,
          }
        end

        before { DiscourseDataExplorer::QueryTag.sync!(query:, names: ["Monthly"]) }

        it "preserves the stored definition", :aggregate_failures do
          update_query

          expect(response).to have_http_status(:ok)
          expect(response_json.fetch("query")).to include(stored_definition)
          expect(stored_query.attributes).to include(stored_definition)
        end

        it "updates group access and tags", :aggregate_failures do
          update_query

          expect(response_json.fetch("query")).to include(
            "group_ids" => [target_group.id],
            "tags" => %w[default users staff],
          )
          expect(stored_query.groups).to contain_exactly(target_group)
          expect(stored_query.tag_names).to contain_exactly("default", "users", "staff")
        end

        context "when tags are cleared" do
          let(:query_parameters) { { tags_present: true } }

          it "removes additional tags without removing automatic tags", :aggregate_failures do
            update_query

            expect(response).to have_http_status(:ok)
            expect(response_json.dig("query", "tags")).to eq(%w[default users])
            expect(stored_query.tag_names).to eq(%w[default users])
          end
        end
      end
    end

    describe "result caching" do
      it "invalidates cache when SQL changes" do
        query = make_query("SELECT 1 as old_value")
        run_query query.id

        expect(
          DiscourseDataExplorer::QueryRunner.cached_result(query, nil, current_user: admin),
        ).to be_present

        put "/admin/plugins/discourse-data-explorer/queries/#{query.id}.json",
            params: {
              query: {
                name: query.name,
                sql: "SELECT 2 as new_value",
                group_ids: [],
              },
            }
        expect(response.status).to eq(200)

        expect(
          DiscourseDataExplorer::QueryRunner.cached_result(query, nil, current_user: admin),
        ).to be_nil
      end

      it "does not invalidate cache when only name changes" do
        query = make_query("SELECT 1")
        run_query query.id

        put "/admin/plugins/discourse-data-explorer/queries/#{query.id}.json",
            params: {
              query: {
                name: "New name",
                sql: query.sql,
                group_ids: [],
              },
            }
        expect(response.status).to eq(200)

        expect(
          DiscourseDataExplorer::QueryRunner.cached_result(query, nil, current_user: admin),
        ).to be_present
      end
    end

    context "with the legacy route" do
      it "serves PUT /admin/plugins/explorer/queries/:id.json" do
        query = make_query("SELECT 1 as value")
        put "/admin/plugins/explorer/queries/#{query.id}.json",
            params: {
              query: {
                name: "Updated via legacy route",
                sql: query.sql,
              },
            }
        expect(response.status).to eq(200)
        expect(query.reload.name).to eq("Updated via legacy route")
      end
    end
  end

  describe "#show" do
    fab!(:admin)

    before { sign_in(admin) }

    context "when default queries are synchronized" do
      include_context "with synchronized default queries"

      before { get "/admin/plugins/discourse-data-explorer/queries/#{existing_query.id}.json" }

      it "serves the current definition with local query state" do
        expect(response_json.fetch("query")).to include(
          "id" => existing_query.id,
          "name" => definition.fetch("name"),
          "sql" => definition.fetch("sql"),
          "group_ids" => [group.id],
          "last_run_at" => existing_query.last_run_at.as_json,
          "tags" => %w[default users staff],
        )
      end

      context "when a default query is hidden" do
        let(:hidden) { true }

        it "returns not found for the query" do
          expect(response).to have_http_status(:not_found)
        end
      end
    end

    it "reports whether the query can be, and is, on the admin dashboard" do
      query = make_query("SELECT 1 as value")

      get "/admin/plugins/discourse-data-explorer/queries/#{query.id}.json"

      expect(response.status).to eq(200)
      expect(response_json["query"]["dashboard_mountable"]).to eq(true)
      expect(response_json["query"]["dashboard_mounted"]).to eq(false)

      AdminDashboardReport.create!(source: "data_explorer_query", identifier: query.id.to_s)

      get "/admin/plugins/discourse-data-explorer/queries/#{query.id}.json"

      expect(response_json["query"]["dashboard_mounted"]).to eq(true)
    end

    it "flags a query with a required parameter as not mountable" do
      query = make_query("-- [params]\n-- int :num\nSELECT :num")

      get "/admin/plugins/discourse-data-explorer/queries/#{query.id}.json"

      expect(response.status).to eq(200)
      expect(response_json["query"]["dashboard_mountable"]).to eq(false)
    end

    it "returns automatic tags so the editor can lock them" do
      user_query = make_query("SELECT 1", tags: ["Staff"])

      get "/admin/plugins/discourse-data-explorer/queries/-42.json"

      expect(response.status).to eq(200)
      expect(response_json["query"]["automatic_tags"]).to eq(%w[default traffic])

      get "/admin/plugins/discourse-data-explorer/queries/#{user_query.id}.json"

      expect(response_json["query"]["automatic_tags"]).to eq(["custom"])
    end

    describe "result caching" do
      it "returns cached results in show response" do
        query = make_query("SELECT 23 as my_value")
        run_query query.id

        get "/admin/plugins/discourse-data-explorer/queries/#{query.id}.json"
        expect(response.status).to eq(200)
        expect(response_json["query"]["cached_result"]).to be_present
        expect(response_json["query"]["cached_result"]["rows"]).to eq([[23]])
        expect(response_json["query"]["cached_result"]["cached_at"]).to be_present
      end

      it "does not return results cached for another user" do
        query = make_query("SELECT 23 as my_value")
        DiscourseDataExplorer::QueryRunner.run(query, nil, current_user: Fabricate(:user))

        get "/admin/plugins/discourse-data-explorer/queries/#{query.id}.json"
        expect(response.status).to eq(200)
        expect(response_json["query"]["cached_result"]).to be_nil
      end

      it "returns no cached_result on cache miss" do
        query = make_query("SELECT 1")
        get "/admin/plugins/discourse-data-explorer/queries/#{query.id}.json"
        expect(response.status).to eq(200)
        expect(response_json["query"]["cached_result"]).to be_nil
      end

      it "uses URL params for cache lookup" do
        query = make_query("-- [params]\n-- int :val = 1\n\nSELECT :val as my_value")

        run_query query.id, val: 5
        run_query query.id, val: 10

        get "/admin/plugins/discourse-data-explorer/queries/#{query.id}.json",
            params: {
              params: { val: "5" }.to_json,
            }
        expect(response_json["query"]["cached_result"]["rows"]).to eq([[5]])

        get "/admin/plugins/discourse-data-explorer/queries/#{query.id}.json",
            params: {
              params: { val: "10" }.to_json,
            }
        expect(response_json["query"]["cached_result"]["rows"]).to eq([[10]])
      end

      it "returns cached result on reload when run with no explicit params" do
        query = make_query("-- [params]\n-- int :val = 1\n\nSELECT :val as my_value")

        post "/admin/plugins/discourse-data-explorer/queries/#{query.id}/run.json"
        expect(response.status).to eq(200)

        get "/admin/plugins/discourse-data-explorer/queries/#{query.id}.json"
        expect(response_json["query"]["cached_result"]).to be_present
      end

      it "handles malformed params in show without error" do
        query = make_query("SELECT 1")
        get "/admin/plugins/discourse-data-explorer/queries/#{query.id}.json",
            params: {
              params: "not-valid-json",
            }
        expect(response.status).to eq(200)
        expect(response_json["query"]["id"]).to eq(query.id)
      end
    end

    context "with the legacy route" do
      it "redirects GET /admin/plugins/explorer/queries/:id to /admin/plugins/discourse-data-explorer/queries/:id" do
        query = make_query("SELECT 1 as value")
        get "/admin/plugins/explorer/queries/#{query.id}"
        expect(response).to redirect_to(
          "/admin/plugins/discourse-data-explorer/queries/#{query.id}",
        )
      end
    end
  end

  describe "#destroy" do
    fab!(:admin)

    before { sign_in(admin) }

    it "returns 404 when query does not exist" do
      delete "/admin/plugins/discourse-data-explorer/queries/999999.json"
      expect(response.status).to eq(404)
    end

    it "hides the query" do
      query = make_query("SELECT 1 as value")

      delete "/admin/plugins/discourse-data-explorer/queries/#{query.id}.json"

      expect(response.status).to eq(200)
      expect(query.reload.hidden).to eq(true)
    end

    it "frees the query's dashboard slot so another report can take it" do
      query = make_query("SELECT 1 as value")
      AdminDashboardReport.create!(source: "data_explorer_query", identifier: query.id.to_s)
      (AdminDashboardReport::VISIBLE_CAP - AdminDashboardReport.count).times do |i|
        AdminDashboardReport.create!(source: "data_explorer_query", identifier: "-#{i + 1}")
      end
      other_query = make_query("SELECT 2 as value")

      delete "/admin/plugins/discourse-data-explorer/queries/#{query.id}.json"

      expect(
        AdminDashboardReport.exists?(source: "data_explorer_query", identifier: query.id.to_s),
      ).to eq(false)

      post "/admin/dashboard/reports/mount.json",
           params: {
             source: "data_explorer_query",
             identifier: other_query.id.to_s,
           }

      expect(response.status).to eq(201)
    end

    context "with the legacy route" do
      it "serves DELETE /admin/plugins/explorer/queries/:id.json" do
        query = make_query("SELECT 1 as value")
        delete "/admin/plugins/explorer/queries/#{query.id}.json"
        expect(response.status).to eq(200)
        expect(query.reload.hidden).to eq(true)
      end
    end
  end

  describe "#run" do
    context "when signed in as an admin" do
      fab!(:admin)

      before { sign_in(admin) }

      context "when default queries are synchronized" do
        include_context "with synchronized default queries"

        it "runs a persisted default query", :aggregate_failures do
          run_query existing_query.id

          expect(response).to have_http_status(:ok)
          expect(existing_query.reload.last_run_at).to be_within(1.second).of(Time.current)
        end
      end

      it "can run queries" do
        query = make_query("SELECT 23 as my_value")
        run_query query.id
        expect(response.status).to eq(200)
        expect(response_json["success"]).to eq(true)
        expect(response_json["errors"]).to eq([])
        expect(response_json["columns"]).to eq(["my_value"])
        expect(response_json["rows"]).to eq([[23]])
        expect(response_json["explain"]).to be_nil
      end

      it "can run and explain queries" do
        query = make_query("SELECT 23 as my_value")
        run_query query.id, {}, true
        expect(response.status).to eq(200)
        expect(response_json["success"]).to eq(true)
        expect(response_json["errors"]).to eq([])
        expect(response_json["columns"]).to eq(["my_value"])
        expect(response_json["rows"]).to eq([[23]])
        expect(response_json["explain"]).to match("Result ")
      end

      it "can process parameters" do
        query = make_query <<~SQL
        -- [params]
        -- int :foo = 34
        SELECT :foo as my_value
        SQL

        run_query query.id, foo: 23
        expect(response.status).to eq(200)
        expect(response_json["errors"]).to eq([])
        expect(response_json["success"]).to eq(true)
        expect(response_json["columns"]).to eq(["my_value"])
        expect(response_json["rows"]).to eq([[23]])

        run_query query.id
        expect(response.status).to eq(200)
        expect(response_json["errors"]).to eq([])
        expect(response_json["success"]).to eq(true)
        expect(response_json["columns"]).to eq(["my_value"])
        expect(response_json["rows"]).to eq([[34]])

        # 2.3 is not an integer
        run_query query.id, foo: "2.3"
        expect(response.status).to eq(422)
        expect(response_json["errors"]).to_not eq([])
        expect(response_json["success"]).to eq(false)
        expect(response_json["errors"].first).to match(/ValidationError/)
      end

      it "can accept parameters as a hash instead of JSON string" do
        query = make_query <<~SQL
        -- [params]
        -- int :foo = 34
        -- string :bar = 'default'
        SELECT :foo as my_value, :bar as text_value
        SQL

        # Test with hash format
        post "/admin/plugins/discourse-data-explorer/queries/#{query.id}/run.json",
             params: {
               params: {
                 foo: 42,
                 bar: "test",
               },
             },
             as: :json
        expect(response.status).to eq(200)
        expect(response_json["success"]).to eq(true)
        expect(response_json["columns"]).to eq(%w[my_value text_value])
        expect(response_json["rows"]).to eq([[42, "test"]])
      end

      it "can accept empty hash for parameters" do
        query = make_query "SELECT 23 as my_value"

        post "/admin/plugins/discourse-data-explorer/queries/#{query.id}/run.json",
             params: {
               params: {
               },
             }
        expect(response.status).to eq(200)
        expect(response_json["success"]).to eq(true)
        expect(response_json["columns"]).to eq(["my_value"])
        expect(response_json["rows"]).to eq([[23]])
      end

      context "when rate limited" do
        def unlimited_request(query_id, headers = {})
          post "/admin/plugins/discourse-data-explorer/queries/#{query_id}/run.json",
               params: {
                 params: {}.to_json,
               },
               headers: headers

          expect(response.status).to eq(200)
        end

        def limited_request(query_id, headers = {})
          post "/admin/plugins/discourse-data-explorer/queries/#{query_id}/run.json",
               params: {
                 params: {}.to_json,
               },
               headers: headers

          expect(response.status).to eq(429)
          expect(response.parsed_body["extras"]).to eq(
            { "wait_seconds" => 9, "time_left" => "9 seconds" },
          )
        end

        before { RateLimiter.enable }

        it "limits query runs from API when using block mode" do
          global_setting :max_data_explorer_api_reqs_per_10_seconds, 1
          global_setting :max_data_explorer_api_req_mode, "block"

          admin = Fabricate(:admin)
          api_key = Fabricate(:api_key, user: admin)

          query = make_query("SELECT 23 as my_value")

          headers = { HTTP_API_KEY: api_key.key, HTTP_API_USERNAME: admin.username }

          now = Time.now
          freeze_time(now)

          unlimited_request(query.id, headers)

          freeze_time(now + 1.second)

          limited_request(query.id, headers)

          freeze_time(now + 10.seconds)

          unlimited_request(query.id, headers)
        end

        it "does not limit query runs from API when using warn mode" do
          global_setting :max_data_explorer_api_reqs_per_10_seconds, 1
          global_setting :max_data_explorer_api_req_mode, "warn"

          admin = Fabricate(:admin)
          api_key = Fabricate(:api_key, user: admin)

          query = make_query("SELECT 23 as my_value")

          headers = { HTTP_API_KEY: api_key.key, HTTP_API_USERNAME: admin.username }

          freeze_time

          unlimited_request(query.id, headers)

          Discourse.expects(:warn).once

          unlimited_request(query.id, headers)
        end

        it "does not limit query runs from UI" do
          global_setting :max_data_explorer_api_reqs_per_10_seconds, 1
          global_setting :max_data_explorer_api_req_mode, "block"

          query = make_query("SELECT 23 as my_value")

          freeze_time

          unlimited_request(query.id)
          unlimited_request(query.id)
        end
      end

      it "doesn't allow you to modify the database #1" do
        p = create_post

        query = make_query <<~SQL
        UPDATE posts SET cooked = '<p>you may already be a winner!</p>' WHERE id = #{p.id}
        RETURNING id
        SQL

        run_query query.id
        p.reload

        # Manual Test - comment out the following lines:
        #   DB.exec "SET TRANSACTION READ ONLY"
        #   raise ActiveRecord::Rollback
        # This test should fail on the below check.
        expect(p.cooked).to_not match(/winner/)
        expect(response.status).to eq(422)
        expect(response_json["errors"]).to_not eq([])
        expect(response_json["success"]).to eq(false)
        expect(response_json["errors"].first).to match(/read-only transaction/)
      end

      it "doesn't allow you to modify the database #2" do
        p = create_post

        query = make_query <<~SQL
          SELECT 1
        )
        SELECT * FROM query;
        RELEASE SAVEPOINT active_record_1;
        SET TRANSACTION READ WRITE;
        UPDATE posts SET cooked = '<p>you may already be a winner!</p>' WHERE id = #{p.id};
        SAVEPOINT active_record_1;
        SET TRANSACTION READ ONLY;
        WITH query AS (
          SELECT 1
        SQL

        run_query query.id
        p.reload

        # Manual Test - change out the following line:
        #
        #  module DiscourseDataExplorer
        #   def self.run_query(...)
        #     if query.sql =~ /;/
        #
        # to
        #
        #     if false && query.sql =~ /;/
        #
        # Afterwards, this test should fail on the below check.
        expect(p.cooked).to_not match(/winner/)
        expect(response.status).to eq(422)
        expect(response_json["errors"]).to_not eq([])
        expect(response_json["success"]).to eq(false)
        expect(response_json["errors"].first).to match(/semicolon/)
      end

      it "doesn't allow you to lock rows" do
        query = make_query <<~SQL
        SELECT id FROM posts FOR UPDATE
        SQL

        run_query query.id
        expect(response.status).to eq(422)
        expect(response_json["errors"]).to_not eq([])
        expect(response_json["success"]).to eq(false)
        expect(response_json["errors"].first).to match(/read-only transaction/)
      end

      it "doesn't allow you to create a table" do
        query = make_query <<~SQL
        CREATE TABLE mytable (id serial)
        SQL

        run_query query.id
        expect(response.status).to eq(422)
        expect(response_json["errors"]).to_not eq([])
        expect(response_json["success"]).to eq(false)
        expect(response_json["errors"].first).to match(/read-only transaction|syntax error/)
      end

      it "doesn't allow you to break the transaction" do
        query = make_query <<~SQL
        COMMIT
        SQL

        run_query query.id
        expect(response.status).to eq(422)
        expect(response_json["errors"]).to_not eq([])
        expect(response_json["success"]).to eq(false)
        expect(response_json["errors"].first).to match(/syntax error/)

        query.sql = <<~SQL
        )
        SQL

        run_query query.id
        expect(response.status).to eq(422)
        expect(response_json["errors"]).to_not eq([])
        expect(response_json["success"]).to eq(false)
        expect(response_json["errors"].first).to match(/syntax error/)

        query.sql = <<~SQL
        RELEASE SAVEPOINT active_record_1
        SQL

        run_query query.id
        expect(response.status).to eq(422)
        expect(response_json["errors"]).to_not eq([])
        expect(response_json["success"]).to eq(false)
        expect(response_json["errors"].first).to match(/syntax error/)
      end

      it "can export data in CSV format" do
        query = make_query("SELECT 23 as my_value")
        post "/admin/plugins/discourse-data-explorer/queries/#{query.id}/run.json",
             params: {
               download: 1,
             }
        expect(response.status).to eq(200)
      end

      it "runs a downloaded query as the current user" do
        query = make_query("-- [params]\n-- current_user_id :me\n\nSELECT :me AS user_id")

        post "/admin/plugins/discourse-data-explorer/queries/#{query.id}/run.json",
             params: {
               download: 1,
             }

        expect(response.status).to eq(200)
        expect(response.parsed_body["rows"]).to eq([[admin.id]])
      end

      context "with the `limit` parameter" do
        before do
          create_post
          create_post
          create_post
        end

        it "limits the results in the JSON response" do
          SiteSetting.data_explorer_query_result_limit = 2
          query = make_query <<~SQL
            SELECT id FROM posts
          SQL

          run_query query.id
          expect(response_json["rows"].count).to eq(2)

          post "/admin/plugins/discourse-data-explorer/queries/#{query.id}/run.json",
               params: {
                 limit: 1,
               }
          expect(response_json["rows"].count).to eq(1)

          post "/admin/plugins/discourse-data-explorer/queries/#{query.id}/run.json",
               params: {
                 limit: DiscourseDataExplorer::QUERY_RESULT_MAX_LIMIT + 1,
               }
          expect(response.status).to eq(400)
        end

        it "limits the results in the CSV download" do
          query = make_query <<~SQL
            SELECT id FROM posts
          SQL

          stub_const(DiscourseDataExplorer, "QUERY_RESULT_MAX_LIMIT", 2) do
            post "/admin/plugins/discourse-data-explorer/queries/#{query.id}/run.csv",
                 params: {
                   download: 1,
                 }
            expect(response.body.split("\n").count).to eq(3)

            post "/admin/plugins/discourse-data-explorer/queries/#{query.id}/run.csv",
                 params: {
                   download: 1,
                   limit: 1,
                 }
            expect(response.body.split("\n").count).to eq(2)

            post "/admin/plugins/discourse-data-explorer/queries/#{query.id}/run.csv",
                 params: {
                   download: 1,
                   limit: DiscourseDataExplorer::QUERY_RESULT_MAX_LIMIT + 1,
                 }
            expect(response.body.split("\n").count).to eq(3)
          end
        end
      end

      describe "result caching" do
        it "caches results after running a query" do
          query = make_query("SELECT 23 as my_value")

          run_query query.id
          expect(response.status).to eq(200)

          cached = DiscourseDataExplorer::QueryRunner.cached_result(query, nil, current_user: admin)
          expect(cached).to be_present
          expect(cached[:rows]).to eq([[23]])
        end

        it "does not cache results with explain" do
          query = make_query("SELECT 1")
          post "/admin/plugins/discourse-data-explorer/queries/#{query.id}/run.json",
               params: {
                 explain: "true",
               }
          expect(response.status).to eq(200)

          cached = DiscourseDataExplorer::QueryRunner.cached_result(query, nil, current_user: admin)
          expect(cached).to be_nil
        end

        it "does not cache queries with internal params" do
          query = make_query("-- [params]\n-- current_user_id :me\n\nSELECT :me as user_id")

          run_query query.id
          expect(response.status).to eq(200)

          cached = DiscourseDataExplorer::QueryRunner.cached_result(query, nil, current_user: admin)
          expect(cached).to be_nil
        end

        it "does not cache results when a non-default limit is used" do
          query = make_query("SELECT 1")
          post "/admin/plugins/discourse-data-explorer/queries/#{query.id}/run.json",
               params: {
                 limit: 1,
               }
          expect(response.status).to eq(200)

          cached = DiscourseDataExplorer::QueryRunner.cached_result(query, nil, current_user: admin)
          expect(cached).to be_nil
        end

        it "rejects malformed params in run" do
          query = make_query("SELECT 1")
          post "/admin/plugins/discourse-data-explorer/queries/#{query.id}/run.json",
               params: {
                 params: "not-valid-json",
               }
          expect(response.status).to eq(422)
        end

        it "rejects malformed params in download" do
          query = make_query("SELECT 1")
          post "/admin/plugins/discourse-data-explorer/queries/#{query.id}/run.json",
               params: {
                 download: 1,
                 params: "not-valid-json",
               }
          expect(response.status).to eq(422)
        end
      end

      context "with the legacy route" do
        it "serves POST /admin/plugins/explorer/queries/:id/run.json" do
          query = make_query("SELECT 42 as legacy_value")
          post "/admin/plugins/explorer/queries/#{query.id}/run.json",
               params: {
                 params: {}.to_json,
               }
          expect(response.status).to eq(200)
          expect(response.parsed_body["success"]).to eq(true)
          expect(response.parsed_body["columns"]).to eq(["legacy_value"])
          expect(response.parsed_body["rows"]).to eq([[42]])
        end

        it "serves POST /admin/plugins/explorer/queries/:id/run without .json suffix or Accept header" do
          query = make_query("SELECT 42 as legacy_value")
          post "/admin/plugins/explorer/queries/#{query.id}/run",
               params: {
                 params: {}.to_json,
               },
               headers: {
                 "Accept" => "",
               }
          expect(response.status).to eq(200)
          expect(response.parsed_body["success"]).to eq(true)
          expect(response.parsed_body["columns"]).to eq(["legacy_value"])
          expect(response.parsed_body["rows"]).to eq([[42]])
        end
      end
    end

    context "when signed in as a regular user" do
      fab!(:user)

      before { sign_in(user) }

      it "cannot access admin endpoints" do
        query = make_query("SELECT 1 as value")
        post "/admin/plugins/discourse-data-explorer/queries/#{query.id}/run.json"
        expect(response.status).to eq(403)
      end
    end
  end

  describe "#preview" do
    context "when signed in as an admin" do
      fab!(:admin)

      before { sign_in(admin) }

      it "runs unsaved SQL and returns the result" do
        post "/admin/plugins/discourse-data-explorer/queries/preview.json",
             params: {
               sql: "SELECT 23 AS my_value",
             }

        expect(response.status).to eq(200)
        expect(response_json["success"]).to eq(true)
        expect(response_json["columns"]).to eq(["my_value"])
        expect(response_json["rows"]).to eq([[23]])
      end

      it "does not persist a query" do
        expect {
          post "/admin/plugins/discourse-data-explorer/queries/preview.json",
               params: {
                 sql: "SELECT 23 AS my_value",
               }
        }.not_to change { DiscourseDataExplorer::Query.count }
      end

      it "returns a 422 with errors for invalid SQL" do
        post "/admin/plugins/discourse-data-explorer/queries/preview.json",
             params: {
               sql: "SELECT * FROM table_that_does_not_exist",
             }

        expect(response.status).to eq(422)
        expect(response_json["success"]).to eq(false)
        expect(response_json["errors"]).not_to be_empty
      end

      it "requires the sql parameter" do
        post "/admin/plugins/discourse-data-explorer/queries/preview.json"
        expect(response.status).to eq(400)
      end
    end

    context "when signed in as a regular user" do
      fab!(:user)

      before { sign_in(user) }

      it "cannot preview unsaved SQL" do
        post "/admin/plugins/discourse-data-explorer/queries/preview.json",
             params: {
               sql: "SELECT 1 as value",
             }
        expect(response.status).to eq(403)
      end
    end
  end

  describe "#group_reports_index" do
    fab!(:user)
    fab!(:group) { Fabricate(:group, users: [user]) }

    before { sign_in(user) }

    it "only returns queries that the group has access to" do
      group.add(user)
      make_query("SELECT 1 as value", { name: "A" }, ["#{group.id}"])

      get "/g/#{group.name}/reports.json"
      expect(response.status).to eq(200)
      expect(response_json["queries"].length).to eq(1)
      expect(response_json["queries"][0]["name"]).to eq("A")
    end

    it "returns a 404 when the user should not have access to the query " do
      other_user = Fabricate(:user)
      sign_in(other_user)

      get "/g/#{group.name}/reports.json"
      expect(response.status).to eq(404)
    end

    it "return a 200 when the user has access the the query" do
      group.add(user)

      get "/g/#{group.name}/reports.json"
      expect(response.status).to eq(200)
    end

    it "does not return hidden queries" do
      group.add(user)
      make_query("SELECT 1 as value", { name: "A", hidden: true }, ["#{group.id}"])
      make_query("SELECT 1 as value", { name: "B" }, ["#{group.id}"])

      get "/g/#{group.name}/reports.json"
      expect(response.status).to eq(200)
      expect(response_json["queries"].length).to eq(1)
      expect(response_json["queries"][0]["name"]).to eq("B")
    end
  end

  describe "#group_reports_run" do
    fab!(:user)
    fab!(:group) { Fabricate(:group, users: [user]) }

    before { sign_in(user) }

    it "runs the query" do
      query = make_query("SELECT 1828 as value", { name: "B" }, ["#{group.id}"])

      post "/g/#{group.name}/reports/#{query.id}/run.json"
      expect(response.status).to eq(200)
      expect(response.parsed_body["success"]).to eq(true)
      expect(response.parsed_body["columns"]).to eq(["value"])
      expect(response.parsed_body["rows"]).to eq([[1828]])
      expect(response.parsed_body.keys).not_to include("column_schema", "truncated")
    end

    it "does not include post relations the user cannot see" do
      private_post =
        Fabricate(
          :private_message_post,
          raw: "Ssshh! This hidden data explorer excerpt must not leak.",
        )
      visible_post = Fabricate(:post, raw: "Visible data explorer excerpt may render.")
      guardian = user.guardian
      expect(guardian.can_see_post?(private_post)).to eq(false)
      expect(guardian.can_see_post?(visible_post)).to eq(true)

      query_sql = <<~SQL
        SELECT #{private_post.id} AS post_id
        UNION ALL
        SELECT #{visible_post.id} AS post_id
      SQL
      query = make_query(query_sql, { name: "Posts" }, [group.id.to_s])

      post "/g/#{group.name}/reports/#{query.id}/run.json"

      expect(response.status).to eq(200)
      post_relations = response.parsed_body["relations"]["post"]
      expect(post_relations).to contain_exactly(include("id" => visible_post.id))
      expect(response.body).to include(visible_post.raw)
      expect(response.body).not_to include(private_post.raw)
    end

    it "does not include topic relations the user cannot see" do
      private_topic =
        Fabricate(
          :private_message_topic,
          title: "Ssshh this hidden data explorer topic must not leak",
        )
      visible_topic = Fabricate(:topic, title: "Visible data explorer topic may render")
      guardian = user.guardian
      expect(guardian.can_see_topic?(private_topic)).to eq(false)
      expect(guardian.can_see_topic?(visible_topic)).to eq(true)

      query_sql = <<~SQL
        SELECT #{private_topic.id} AS topic_id
        UNION ALL
        SELECT #{visible_topic.id} AS topic_id
      SQL
      query = make_query(query_sql, { name: "Topics" }, [group.id.to_s])

      post "/g/#{group.name}/reports/#{query.id}/run.json"

      expect(response.status).to eq(200)
      topic_relations = response.parsed_body["relations"]["topic"]
      expect(topic_relations).to contain_exactly(include("id" => visible_topic.id))
      expect(response.body).to include(visible_topic.title)
      expect(response.body).not_to include(private_topic.title)
    end

    it "prevents nested params from injecting SQL" do
      victim = Fabricate(:user, email: "victim@example.com")
      query = make_query(<<~SQL, { name: "Parameterized Query" }, [group.id.to_s])
          -- [params]
          -- string :first_value
          -- string :second
          SELECT :first_value AS value
        SQL

      post "/g/#{group.name}/reports/#{query.id}/run.json",
           params: {
             params: {
               first_value: ":second",
               second: "UNION SELECT email FROM user_emails --",
             },
           }

      expect(response.status).to eq(200)
      expect(response.parsed_body["success"]).to eq(true)
      expect(response.parsed_body["rows"]).to eq([[":second"]])
      expect(response.body).not_to include(victim.email)
    end

    it "prevents params from injecting SQL through parameter declaration comments" do
      victim = Fabricate(:user, email: "victim@example.com")
      query = make_query(<<~SQL, { name: "Parameterized Query" }, [group.id.to_s])
          -- [params]
          -- string :injection
          SELECT 'safe' AS value
        SQL

      post "/g/#{group.name}/reports/#{query.id}/run.json",
           params: {
             params: {
               injection: "ignored\nSELECT email FROM user_emails UNION ALL --",
             },
           }

      expect(response.status).to eq(200)
      expect(response.parsed_body["success"]).to eq(true)
      expect(response.parsed_body["rows"]).to eq([["safe"]])
      expect(response.body).not_to include(victim.email)
    end

    it "can accept parameters as a hash" do
      query_string = <<~SQL
      -- [params]
      -- int :num = 100
      SELECT :num as value
      SQL
      query = make_query(query_string, { name: "Parameterized Query" }, ["#{group.id}"])

      post "/g/#{group.name}/reports/#{query.id}/run.json", params: { params: { num: 999 } }
      expect(response.status).to eq(200)
      expect(response.parsed_body["success"]).to eq(true)
      expect(response.parsed_body["columns"]).to eq(["value"])
      expect(response.parsed_body["rows"]).to eq([[999]])
    end

    it "returns a 404 when the user should not have access to the query " do
      group.add(user)
      query = make_query("SELECT 1 as value", {}, [])

      post "/g/#{group.name}/reports/#{query.id}/run.json"
      expect(response.status).to eq(404)
    end

    it "return a 200 when the user has access the the query" do
      group.add(user)
      query = make_query("SELECT 1 as value", {}, [group.id.to_s])

      post "/g/#{group.name}/reports/#{query.id}/run.json"
      expect(response.status).to eq(200)
    end

    it "return a 404 when the query is hidden" do
      group.add(user)
      query = make_query("SELECT 1 as value", { hidden: true }, [group.id.to_s])

      post "/g/#{group.name}/reports/#{query.id}/run.json"
      expect(response.status).to eq(404)
    end

    context "with parameterized and restricted SQL" do
      fab!(:user) do
        Fabricate(:user, username: SecureRandom.hex(8), email: "#{SecureRandom.hex(8)}@example.com")
      end
      fab!(:group) { Fabricate(:group, name: SecureRandom.hex(8), users: [user]) }

      before do
        SiteSetting.data_explorer_enabled = true
        sign_in(user)
      end

      def create_report
        query = DiscourseDataExplorer::Query.create!(name: "Parameterized Query", sql: <<~SQL)
              -- [params]
              -- string :value
              SELECT $sql$:value$sql$ AS value
            SQL
        query.query_groups.create!(group: group)
        query
      end

      it "does not disclose an admin-only query predicate in explain output to group members" do
        query =
          DiscourseDataExplorer::Query.create!(
            name: "Shared report",
            sql: "SELECT id FROM users WHERE username = 'admin-only-query-predicate'",
          )
        query.query_groups.create!(group: group)

        post "/g/#{group.name}/reports/#{query.id}/run.json", params: { explain: "true" }

        expect(response.status).to eq(200)
        expect(response.parsed_body["explain"]).to be_nil
        expect(response.body).not_to include("admin-only-query-predicate")
      end

      it "rejects a group member's parameter inside a dollar-quoted literal" do
        victim =
          Fabricate(
            :user,
            username: SecureRandom.hex(8),
            email: "#{SecureRandom.hex(8)}@example.com",
          )
        query = create_report
        payload = <<~SQL.chomp
          harmless$sql$) SELECT * FROM query;
          WITH query AS (
          SELECT email FROM user_emails WHERE user_id = #{victim.id} --
        SQL

        post "/g/#{group.name}/reports/#{query.id}/run.json", params: { params: { value: payload } }

        expect(response.status).to eq(422)
        expect(response.parsed_body["errors"]).to eq(
          [
            "DiscourseDataExplorer::ValidationError: Parameters cannot be used inside dollar-quoted literals",
          ],
        )
        expect(response.body).not_to include(victim.email)
      end

      it "rejects a benign group report parameter inside a dollar-quoted literal" do
        query = create_report

        post "/g/#{group.name}/reports/#{query.id}/run.json",
             params: {
               params: {
                 value: "expected value",
               },
             }

        expect(response.status).to eq(422)
        expect(response.parsed_body["errors"]).to eq(
          [
            "DiscourseDataExplorer::ValidationError: Parameters cannot be used inside dollar-quoted literals",
          ],
        )
      end
    end
  end

  describe "#group_reports_show" do
    context "when signed in as a group member" do
      fab!(:user)
      fab!(:group) { Fabricate(:group, users: [user]) }

      before { sign_in(user) }

      it "returns a 404 when the user should not have access to the query " do
        query = make_query("SELECT 1 as value", {}, [])

        get "/g/#{group.name}/reports/#{query.id}.json"
        expect(response.status).to eq(404)
      end

      it "return a 200 when the user has access the the query" do
        query = make_query("SELECT 1 as value", {}, [group.id.to_s])

        get "/g/#{group.name}/reports/#{query.id}.json"
        expect(response.status).to eq(200)
      end

      it "leaves out a default email address the user cannot see" do
        other_user = Fabricate(:user)
        query = make_query(<<~SQL, {}, [group.id.to_s])
          -- [params]
          -- user_id :user = #{other_user.email}
          SELECT :user AS user_id
        SQL

        get "/g/#{group.name}/reports/#{query.id}.json"

        expect(response.status).to eq(200)
        expect(response.body).not_to include(other_user.email)
      end

      it "does not expose admin dashboard state" do
        query = make_query("SELECT 1 as value", {}, [group.id.to_s])

        get "/g/#{group.name}/reports/#{query.id}.json"
        expect(response.status).to eq(200)
        expect(response_json["query"]).not_to have_key("dashboard_mountable")
        expect(response_json["query"]).not_to have_key("dashboard_mounted")
      end

      it "return a 404 when the query is hidden" do
        query = make_query("SELECT 1 as value", { hidden: true }, [group.id.to_s])

        get "/g/#{group.name}/reports/#{query.id}.json"
        expect(response.status).to eq(404)
      end
    end

    describe "SQL visibility" do
      fab!(:user)
      fab!(:moderator)
      fab!(:admin)
      fab!(:group) { Fabricate(:group, users: [user]) }

      it "omits SQL from group report details for group members" do
        sign_in(user)
        query = make_query("SELECT 1977 as leaked_value", {}, [group.id.to_s])

        get "/g/#{group.name}/reports/#{query.id}.json"

        expect(response.status).to eq(200)
        expect(response_json["query"]).not_to have_key("sql")
        expect(response.body).not_to include(query.sql)
      end

      it "omits SQL from group report details for moderators" do
        group.add(moderator)
        sign_in(moderator)
        query = make_query("SELECT 1984 as leaked_value", {}, [group.id.to_s])

        get "/g/#{group.name}/reports/#{query.id}.json"

        expect(response.status).to eq(200)
        expect(response_json["query"]).not_to have_key("sql")
        expect(response.body).not_to include(query.sql)
      end

      it "includes SQL in group report details for admins" do
        sign_in(admin)
        query = make_query("SELECT 1978 as admin_visible_value", {}, [group.id.to_s])

        get "/g/#{group.name}/reports/#{query.id}.json"

        expect(response.status).to eq(200)
        expect(response_json["query"]["sql"]).to eq(query.sql)
        expect(response.body).to include(query.sql)
      end
    end
  end

  describe "#public_run" do
    fab!(:user)
    fab!(:group) { Fabricate(:group, users: [user]) }

    before { sign_in(user) }

    it "runs the query for a user with access" do
      group.add(user)
      query = make_query("SELECT 1828 as value", { name: "B" }, [group.id.to_s])

      get "/data-explorer/queries/#{query.id}/run.json"
      expect(response.status).to eq(200)
      expect(response.parsed_body["success"]).to eq(true)
      expect(response.parsed_body["columns"]).to eq(["value"])
      expect(response.parsed_body["rows"]).to eq([[1828]])
    end

    it "describes the ordered types of a parameterized query with no rows" do
      group.add(user)
      query = make_query(<<~SQL, {}, [group.id])
          -- [params]
          -- int :value
          SELECT CAST(:value AS bigint) AS id, 12.345::numeric(12,3) AS amount,
                 NULL::date AS reported_on, SUM(1) OVER ()::numeric AS total
        SQL

      get "/data-explorer/queries/#{query.id}/run.json",
          params: {
            typed: true,
            limit: 0,
            params: { value: "42" }.to_json,
          }

      expect(response.status).to eq(200)
      expect(response.parsed_body).to include(
        "columns" => %w[id amount reported_on total],
        "column_schema" => [
          { "name" => "id", "type" => "int8" },
          { "name" => "amount", "type" => "numeric", "precision" => 12, "scale" => 3 },
          { "name" => "reported_on", "type" => "date" },
          { "name" => "total", "type" => "numeric" },
        ],
        "rows" => [],
        "result_count" => 0,
      )
    end

    it "preserves the textual values and SQL nulls in typed rows" do
      group.add(user)
      query = make_query(<<~SQL, {}, [group.id])
          SELECT 12345.123456789123456789::numeric(38,18) AS amount,
                 '2025-11-30 10:30:00.123456'::timestamp AS observed_at,
                 '{"value":1}'::json AS payload, NULL::int AS count
        SQL

      get "/data-explorer/queries/#{query.id}/run.json", params: { typed: true }

      expect(response.status).to eq(200)
      expect(response.parsed_body["rows"]).to eq(
        [["12345.123456789123456789", "2025-11-30 10:30:00.123456", '{"value":1}', nil]],
      )
    end

    it "reports truncation only when there are more rows than the requested limit" do
      group.add(user)
      query =
        make_query("SELECT id FROM generate_series(1, 2) AS ids(id) ORDER BY id", {}, [group.id])

      get "/data-explorer/queries/#{query.id}/run.json", params: { typed: true, limit: 2 }
      expect(response.status).to eq(200)
      expect(response.parsed_body).to include(
        "rows" => [["1"], ["2"]],
        "result_count" => 2,
        "truncated" => false,
      )

      get "/data-explorer/queries/#{query.id}/run.json", params: { typed: true, limit: 1 }
      expect(response.status).to eq(200)
      expect(response.parsed_body).to include(
        "rows" => [["1"]],
        "result_count" => 1,
        "truncated" => true,
      )
    end

    it "rejects the download parameter for typed JSON" do
      group.add(user)
      query = make_query("SELECT 1 AS value", {}, [group.id.to_s])

      get "/data-explorer/queries/#{query.id}/run.json", params: { typed: true, download: true }

      expect(response.status).to eq(400)
      expect(response.parsed_body.fetch("errors").join).to include("download")
    end

    it "rejects negative limits in CSV downloads" do
      query = make_query("SELECT 1 AS value", {}, [group.id.to_s])

      get "/data-explorer/queries/#{query.id}/run.csv", params: { download: 1, limit: -1 }

      expect(response.status).to eq(400)
      expect(response.body).to include("You supplied invalid parameters to the request: limit")
    end

    it "returns 404 when the user does not have access" do
      # query restricted to another group, user is not a member
      other_group = Fabricate(:group)
      query = make_query("SELECT 1 as value", {}, [other_group.id.to_s])

      get "/data-explorer/queries/#{query.id}/run.json"
      expect(response.status).to eq(404)
    end

    it "returns 404 when the query is hidden" do
      group.add(user)
      query = make_query("SELECT 1 as value", { hidden: true }, [group.id.to_s])

      get "/data-explorer/queries/#{query.id}/run.json"
      expect(response.status).to eq(404)
    end

    it "returns 404 when the query has no group assignments" do
      query = make_query("SELECT 1 as value", {}, [])

      get "/data-explorer/queries/#{query.id}/run.json"
      expect(response.status).to eq(404)
    end
  end

  describe "#generate_with_ai" do
    describe "Admin AI query generation" do
      fab!(:admin)

      before do
        sign_in(admin)
        SiteSetting.data_explorer_enabled = true
      end

      it "returns 404 when AI queries are disabled" do
        SiteSetting.data_explorer_ai_queries_enabled = false
        post "/admin/plugins/discourse-data-explorer/queries/generate.json",
             params: {
               ai_description: "show me users",
             }
        expect(response.status).to eq(404)
      end

      it "requires ai_description parameter" do
        post "/admin/plugins/discourse-data-explorer/queries/generate.json"
        expect(response.status).to eq(400)
      end

      it "rejects ai_description over 2000 characters" do
        post "/admin/plugins/discourse-data-explorer/queries/generate.json",
             params: {
               ai_description: "a" * 2001,
             }
        expect(response.status).to eq(400)
      end

      it "enqueues a generation job by default and returns generation_id" do
        post "/admin/plugins/discourse-data-explorer/queries/generate.json",
             params: {
               ai_description: "show me users",
             }

        expect(response.status).to eq(200)
        json = response.parsed_body
        generation_id = json["generation_id"]
        expect(generation_id).to be_present
        expect(json["status"]).to eq("generating")

        job = Jobs::GenerateDeQueryWithAi.jobs.last
        expect(job["args"].first["generation_id"]).to eq(generation_id)
        expect(job["args"].first["user_id"]).to eq(admin.id)
        expect(job["args"].first["ai_description"]).to eq("show me users")
      end

      it "passes existing_sql when provided" do
        post "/admin/plugins/discourse-data-explorer/queries/generate.json",
             params: {
               ai_description: "refine this query",
               existing_sql: "SELECT 1",
             }

        expect(response.status).to eq(200)

        job = Jobs::GenerateDeQueryWithAi.jobs.last
        expect(job["args"].first["existing_sql"]).to eq("SELECT 1")
      end

      it "rate limits requests" do
        RateLimiter.enable

        11.times do
          post "/admin/plugins/discourse-data-explorer/queries/generate.json",
               params: {
                 ai_description: "show me users",
               }
        end

        expect(response.status).to eq(429)
      end
    end
  end
end
