# frozen_string_literal: true

RSpec.describe "Documentation setup assets" do
  fab!(:admin)

  before do
    SiteSetting.documentation_enabled = false
    SiteSetting.documentation_index_editor = true
  end

  it "includes setup assets for admins only when the visual editor is available" do
    sign_in(admin)
    get "/new-category/setup"
    expect(response.body).to include('data-target="documentation"')
    expect(SiteSetting.documentation_enabled).to be(false)

    SiteSetting.documentation_index_editor = false
    get "/new-category/setup"
    expect(response).to be_successful
    expect(response.body).not_to include('data-target="documentation"')
  end

  it "omits setup assets for moderators who can create categories" do
    SiteSetting.moderators_manage_categories = true
    sign_in(Fabricate(:moderator))
    get "/new-category/setup"
    expect(response).to be_successful
    expect(response.body).to include('data-target="admin"')
    expect(response.body).not_to include('data-target="documentation"')
  end
end
