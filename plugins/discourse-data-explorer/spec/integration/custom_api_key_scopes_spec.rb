# frozen_string_literal: true

describe "API keys scoped to query#run" do
  before { SiteSetting.data_explorer_enabled = true }

  fab!(:query1) do
    DiscourseDataExplorer::Query.create!(name: "Query 1", sql: "SELECT 1 AS query1_res")
  end
  fab!(:query2) do
    DiscourseDataExplorer::Query.create!(name: "Query 2", sql: "SELECT 1 AS query2_res")
  end
  fab!(:admin)

  let(:all_queries_api_key) do
    key = ApiKey.create!
    ApiKeyScope.create!(resource: "data_explorer", action: "run_queries", api_key_id: key.id)
    key
  end

  let(:single_query_api_key) do
    key = ApiKey.create!
    ApiKeyScope.create!(
      resource: "data_explorer",
      action: "run_queries",
      api_key_id: key.id,
      allowed_parameters: {
        "id" => [query1.id.to_s],
      },
    )
    key
  end

  it "cannot hit any other endpoints" do
    get "/latest.json",
        headers: {
          "Api-Key" => all_queries_api_key.key,
          "Api-Username" => admin.username,
        }
    expect(response.status).to eq(403)

    get "/latest.json",
        headers: {
          "Api-Key" => single_query_api_key.key,
          "Api-Username" => admin.username,
        }
    expect(response.status).to eq(403)

    get "/u/#{admin.username}.json",
        headers: {
          "Api-Key" => all_queries_api_key.key,
          "Api-Username" => admin.username,
        }
    expect(response.status).to eq(403)

    get "/u/#{admin.username}.json",
        headers: {
          "Api-Key" => single_query_api_key.key,
          "Api-Username" => admin.username,
        }
    expect(response.status).to eq(403)
  end

  it "can only run the queries they're allowed to run" do
    expect {
      post "/admin/plugins/discourse-data-explorer/queries/#{query1.id}/run.json",
           headers: {
             "Api-Key" => single_query_api_key.key,
             "Api-Username" => admin.username,
           }
    }.to change { query1.reload.last_run_at }
    expect(response.status).to eq(200)
    expect(response.parsed_body["success"]).to eq(true)
    expect(response.parsed_body["columns"]).to eq(["query1_res"])

    expect {
      post "/admin/plugins/discourse-data-explorer/queries/#{query2.id}/run.json",
           headers: {
             "Api-Key" => single_query_api_key.key,
             "Api-Username" => admin.username,
           },
           params: {
             id: query1.id,
           }
    }.not_to change { query2.reload.last_run_at }
    expect(response.status).to eq(403)
  end

  it "can run all queries if they're not restricted to any queries" do
    expect {
      post "/admin/plugins/discourse-data-explorer/queries/#{query1.id}/run.json",
           headers: {
             "Api-Key" => all_queries_api_key.key,
             "Api-Username" => admin.username,
           }
    }.to change { query1.reload.last_run_at }
    expect(response.status).to eq(200)
    expect(response.parsed_body["success"]).to eq(true)
    expect(response.parsed_body["columns"]).to eq(["query1_res"])

    expect {
      post "/admin/plugins/discourse-data-explorer/queries/#{query2.id}/run.json",
           headers: {
             "Api-Key" => all_queries_api_key.key,
             "Api-Username" => admin.username,
           }
    }.to change { query2.reload.last_run_at }
    expect(response.status).to eq(200)
    expect(response.parsed_body["success"]).to eq(true)
    expect(response.parsed_body["columns"]).to eq(["query2_res"])
  end

  it "can request typed results via the GET public route only for allowed queries" do
    expect {
      get "/data-explorer/queries/#{query1.id}/run.json",
          params: {
            typed: true,
          },
          headers: {
            "Api-Key" => single_query_api_key.key,
            "Api-Username" => admin.username,
          }
    }.to change { query1.reload.last_run_at }
    expect(response.status).to eq(200)
    expect(response.parsed_body["success"]).to eq(true)
    expect(response.parsed_body["column_schema"]).to eq(
      [{ "name" => "query1_res", "type" => "int4" }],
    )

    expect {
      get "/data-explorer/queries/#{query2.id}/run.json",
          params: {
            typed: true,
            limit: 0,
          },
          headers: {
            "Api-Key" => single_query_api_key.key,
            "Api-Username" => admin.username,
          }
    }.not_to change { query2.reload.last_run_at }
    expect(response.status).to eq(403)
  end
end

describe "API keys scoped to managing queries" do
  before { SiteSetting.data_explorer_enabled = true }

  fab!(:query) { DiscourseDataExplorer::Query.create!(name: "Query", sql: "SELECT 1") }
  fab!(:admin)

  let(:api_key) do
    key = ApiKey.create!
    ApiKeyScope.create!(resource: "data_explorer", action: "manage_queries", api_key_id: key.id)
    key
  end
  let(:headers) { { "Api-Key" => api_key.key, "Api-Username" => admin.username } }

  it "can edit and preview queries but not run saved ones" do
    put "/admin/plugins/discourse-data-explorer/queries/#{query.id}.json",
        headers:,
        params: {
          query: {
            sql: "SELECT 2",
          },
        }
    expect(response.status).to eq(200)
    expect(query.reload.sql).to eq("SELECT 2")

    post "/admin/plugins/discourse-data-explorer/queries/preview.json",
         headers:,
         params: {
           sql: "SELECT 1 AS preview_res",
         }
    expect(response.status).to eq(200)
    expect(response.parsed_body["columns"]).to eq(["preview_res"])

    post "/admin/plugins/discourse-data-explorer/queries/#{query.id}/run.json", headers: headers
    expect(response.status).to eq(403)
  end
end
