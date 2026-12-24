# frozen_string_literal: true

RSpec.describe "homepage crawler view" do
  before do
    SiteSetting.site_description = "This is a test description"
    SiteSetting.has_login_hint = false
  end

  it "displays the site description on the homepage" do
    get "/", headers: { "HTTP_USER_AGENT" => "Googlebot" }

    expect(response.status).to eq(200)
    expect(response.body).to include("<p>This is a test description</p>")
    expect(response.body).to include(
      "<meta name=\"description\" content=\"This is a test description\">",
    )
  end

  it "uses the configured crawler route when a custom homepage is enabled" do
    ThemeModifierHelper.any_instance.stubs(:custom_homepage).returns(true)
    SiteSetting.custom_homepage_crawler_route = "categories"
    category = Fabricate(:category, name: "Crawler Category")

    get "/", headers: { "HTTP_USER_AGENT" => "Googlebot" }

    expect(response.status).to eq(200)
    expect(response.body).to include(category.name)
    expect(response.body).not_to include("crawler-view-anon-menu")
  end

  it "does not display the site description on another route" do
    get "/top", headers: { "HTTP_USER_AGENT" => "Googlebot" }

    expect(response.status).to eq(200)
    expect(response.body).not_to include("<p>This is a test description</p>")
    # but still includes the meta tag
    expect(response.body).to include(
      "<meta name=\"description\" content=\"This is a test description\">",
    )
  end
end
