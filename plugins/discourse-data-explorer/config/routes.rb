# frozen_string_literal: true

DiscourseDataExplorer::Engine.routes.draw do
  root to: "query#index"
  get "queries" => "query#index"
  get "queries/new" => "query#index"
  get "queries/:id" => "query#show", :constraints => { id: /-?\d+/ }
  get "queries/:id/history" => "query#index", :constraints => { id: /-?\d+/ }

  scope "/", defaults: { format: :json } do
    get "schema" => "query#schema"
    get "groups" => "query#groups"
    get "queries/tags" => "query#tags"
    post "queries/generate" => "query#generate_with_ai"
    post "queries/preview" => "query#preview"
    post "queries" => "query#create"
    put "queries/:id" => "query#update"
    delete "queries/:id" => "query#destroy"
    post "queries/:id/run" => "query#run", :constraints => { format: /(json|csv)/ }
    get "queries/:query_id/versions" => "query_versions#index"
    post "queries/:query_id/versions/:version_number/restore" => "query_versions#restore"
  end
end

Discourse::Application.routes.draw do
  get "/api/data-explorer/queries" => "discourse_data_explorer/queries#index"
  post "/api/data-explorer/queries" => "discourse_data_explorer/queries#create"
  patch "/api/data-explorer/queries/:id" => "discourse_data_explorer/queries#update"
  delete "/api/data-explorer/queries/:id" => "discourse_data_explorer/queries#destroy"
  post "/api/data-explorer/queries/:id/restore" => "discourse_data_explorer/queries#restore"
  get "/api/data-explorer/queries/:id" => "discourse_data_explorer/queries#show"
  post "/api/data-explorer/query-runs" => "discourse_data_explorer/query_runs#create"
  get "/api/data-explorer/cached_results/:id" => "discourse_data_explorer/cached_results#show"
  get "/api/data-explorer/queries/:id/cached-result" =>
        "discourse_data_explorer/query_related_resources#show",
      :defaults => {
        relationship: "cached-result",
      }
  get "/api/data-explorer/queries/:id/relationships/cached-result" =>
        "discourse_data_explorer/query_relationships#show",
      :defaults => {
        relationship: "cached-result",
      }
  get "/api/data-explorer/queries/:id/relationships/groups" =>
        "discourse_data_explorer/query_group_relationships#show"
  post "/api/data-explorer/queries/:id/relationships/groups" =>
         "discourse_data_explorer/query_group_relationships#create"
  patch "/api/data-explorer/queries/:id/relationships/groups" =>
          "discourse_data_explorer/query_group_relationships#update"
  delete "/api/data-explorer/queries/:id/relationships/groups" =>
           "discourse_data_explorer/query_group_relationships#destroy"
  get "/api/data-explorer/queries/:id/groups" =>
        "discourse_data_explorer/query_related_resources#index",
      :defaults => {
        relationship: "groups",
      }

  get "/g/:group_name/reports" => "discourse_data_explorer/query#group_reports_index"
  get "/g/:group_name/reports/:id" => "discourse_data_explorer/query#group_reports_show"
  post "/g/:group_name/reports/:id/run" => "discourse_data_explorer/query#group_reports_run"

  # Public API to fetch query results via GET with permission checks
  get "/data-explorer/queries/:id/run" => "discourse_data_explorer/query#public_run",
      :constraints => {
        format: /(json|csv)/,
      }

  mount DiscourseDataExplorer::Engine, at: "/admin/plugins/discourse-data-explorer"
  get "/admin/plugins/explorer" => redirect("/admin/plugins/discourse-data-explorer")
  get "/admin/plugins/explorer/queries" =>
        redirect("/admin/plugins/discourse-data-explorer/queries")
  get "/admin/plugins/explorer/queries/:id" =>
        redirect("/admin/plugins/discourse-data-explorer/queries/%{id}")

  # Legacy /admin/plugins/explorer/ API routes - route directly to controller
  # since redirects don't preserve POST/PUT/DELETE request bodies
  scope "/", defaults: { format: :json } do
    get "/admin/plugins/explorer/schema" => "discourse_data_explorer/query#schema"
    get "/admin/plugins/explorer/groups" => "discourse_data_explorer/query#groups"
    get "/admin/plugins/explorer/queries/tags" => "discourse_data_explorer/query#tags"
    post "/admin/plugins/explorer/queries/generate" =>
           "discourse_data_explorer/query#generate_with_ai"
    post "/admin/plugins/explorer/queries/preview" => "discourse_data_explorer/query#preview"
    post "/admin/plugins/explorer/queries" => "discourse_data_explorer/query#create"
    put "/admin/plugins/explorer/queries/:id" => "discourse_data_explorer/query#update"
    delete "/admin/plugins/explorer/queries/:id" => "discourse_data_explorer/query#destroy"
    post "/admin/plugins/explorer/queries/:id/run" => "discourse_data_explorer/query#run",
         :constraints => {
           format: /(json|csv)/,
         }
  end
end
