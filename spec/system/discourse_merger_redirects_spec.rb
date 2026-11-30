# frozen_string_literal: true

require_relative "../../script/bulk_import/discourse_merger/artifacts"
require_relative "../../script/bulk_import/discourse_merger/redirect_rules"

RSpec.describe "Discourse merge redirects" do
  fab!(:topic)
  fab!(:first_post) { Fabricate(:post, topic:) }
  fab!(:reply) { Fabricate(:post, topic:) }

  it "retains the fragment across the old host and Discourse redirects to a shared reply" do
    SiteSetting.permalink_normalizations =
      BulkImport::DiscourseMerge::RedirectRules.entries("incoming").join("|")
    # Render the native topic HTML so the browser exercises the HTTP redirects directly.
    SiteSetting.crawler_user_agents += "|chrome"
    Fabricate(:permalink, url: "incoming/t/42/3", post: reply)
    anchor = "post_#{reply.post_number}"

    old_origin = "http://old.example.test:#{Capybara.server_port}"
    destination = Discourse.base_url
    old_paths = %w[/t/old-title/42/3?u=alex /p/901/77?u=alex]
    exceptions = { "/p/901/77?u=alex" => "/t/42/3" }
    page.driver.with_playwright_page do |browser|
      browser.route(
        "#{old_origin}/**/*",
        ->(route, request) do
          old_path = URI(request.url).request_uri
          location = "#{destination}/incoming#{exceptions.fetch(old_path, old_path)}"
          route.fulfill(status: 301, headers: { "location" => location }, body: "")
        end,
      )
    end

    old_paths.each do |old_path|
      visit "#{old_origin}#{old_path}##{anchor}"
      expect(page).to have_css("##{anchor}")
      expect(page).to have_current_path(reply.relative_url) { |url| url.fragment == anchor }
    end
  end
end
