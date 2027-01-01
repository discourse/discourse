# frozen_string_literal: true

RSpec.describe "Workflows in the admin navigation" do
  fab!(:admin)

  before { SiteSetting.admin_new_navigation = true }

  it "opens on the list of workflows and ends with settings led by its switch" do
    sign_in(admin)

    get "/admin/features/registry.json"

    workflows =
      response
        .parsed_body
        .dig("adminIa", "features")
        .find { |feature| feature.dig("item", "id") == "workflows" }
    expect(workflows["tabs"].first).to include(
      "id" => "workflows",
      "route" => "adminPlugins.show.discourse-workflows",
    )
    expect(workflows["tabs"].last).to include(
      "id" => "settings",
      "upcomingChange" => "enable_discourse_workflows",
    )
  end
end
