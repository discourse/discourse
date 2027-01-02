# frozen_string_literal: true

RSpec.describe "Workflows among the admin's favorite pages" do
  fab!(:admin)

  let(:url) { "/admin/plugins/discourse-workflows/workflows" }

  def favorites
    get "/admin/features/favorites.json"
    response.parsed_body["pages"].map { _1["url"] }
  end

  before { sign_in(admin) }

  it "is added once, when workflows are on" do
    SiteSetting.enable_discourse_workflows = false
    expect(favorites).not_to include(url)

    SiteSetting.enable_discourse_workflows = true
    expect(favorites.last).to eq(url)

    delete "/admin/features/favorites.json", params: { url: }
    expect(favorites).not_to include(url)
  end
end
