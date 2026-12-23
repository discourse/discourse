# frozen_string_literal: true

describe "Data explorer new query" do
  with_select_controls(false)

  fab!(:admin)

  let(:query_runner) { PageObjects::Pages::DataExplorerQueryRunner.new }

  before do
    SiteSetting.data_explorer_enabled = true
    SiteSetting.data_explorer_ai_queries_enabled = false
    sign_in admin
  end

  # parity: plugin-data-explorer.new-query.creates-query-name-description-sql
  it "creates a query with name, description, SQL, and group access" do
    Fabricate(:group, name: "support")

    query_runner.visit_new_query
    expect(page).to have_css(".query-new__manual-form .right-panel .schema", text: "topics")

    query_runner
      .fill_new_query_name("Test Query")
      .fill_new_query_description("A test description")
      .select_new_query_groups("support")
      .fill_new_query_sql("SELECT 1")
      .submit_new_query

    query = DiscourseDataExplorer::Query.last
    expect(query.name).to eq("Test Query")
    expect(query.description).to eq("A test description")
    expect(query.sql).to eq("SELECT 1")

    expect(page).to have_current_path("/admin/plugins/discourse-data-explorer/queries/#{query.id}")
    expect(query_runner).to have_query_name("Test Query")
    expect(query_runner).to have_query_description("A test description")
    expect(query_runner).to have_query_groups("support")

    page.refresh

    expect(query_runner).to have_query_groups("support")
  end

  # parity: plugin-data-explorer.new-query.navigates-new-query-page-index
  it "navigates to the new query page from the index" do
    visit("/admin/plugins/discourse-data-explorer/queries")
    find(".d-page-subheader .btn-primary").click
    expect(page).to have_current_path("/admin/plugins/discourse-data-explorer/queries/new")
  end

  # parity: plugin-data-explorer.new-query.creates-query-name-only-fresh
  it "creates a query with name only from a fresh new-query page" do
    query_runner.visit_new_query.fill_new_query_name("Name Only Query").submit_new_query

    query = DiscourseDataExplorer::Query.last
    expect(query.name).to eq("Name Only Query")

    expect(page).to have_current_path("/admin/plugins/discourse-data-explorer/queries/#{query.id}")
    expect(query_runner).to have_query_name("Name Only Query")
  end
end
