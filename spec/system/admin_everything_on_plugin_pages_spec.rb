# frozen_string_literal: true

RSpec.describe "Plugin admin pages with everything on" do
  include_context "with everything on"

  fab!(:admin)

  before do
    skip("needs LOAD_PLUGINS=1") if Discourse.plugins.empty?
    sign_in(admin)
  end

  # parity: everything-on.plugin-pages.render
  it "opens every plugin page on its first tab, inside a feature" do
    unframed = []
    landings =
      Discourse
        .visible_plugins
        .filter_map { |plugin| plugin.full_admin_route&.dig(:location) }
        .to_h do |location|
          visit("/admin/plugins/#{location}")
          expect(page).to have_current_path(%r{\A/admin/plugins/#{location}/})
          expect(page).to have_css(".d-page-header__title")
          if page.has_css?(".admin-feature-item", wait: 0)
            expect(page).to have_no_css(".d-breadcrumbs__item:last-child", text: /\ASettings\z/)
          else
            expect(page).to have_css(".d-breadcrumbs__item:nth-child(3)")
            unframed << location
          end
          [location, page.current_path.delete_prefix("/admin/plugins/#{location}/")]
        end

    # Out of the navigation (Lindsey, PM 420271 post 87).
    expect(unframed).to contain_exactly("discourse-cakeday", "discourse-narrative-bot")

    expect(landings).to eq(
      landings
        .keys
        .index_with("settings")
        .merge(
          {
            "discourse-ai" => "ai-features",
            "automation" => "automation",
            "blog" => "blogs",
            "discourse-captcha" => "test",
            "chat" => "hooks",
            "discourse-chat-integration" => "providers",
            "discourse-data-explorer" => "queries",
            "discourse-events" => "holidays",
            "discourse-gamification" => "leaderboards",
            "discourse-adplugin" => "house-ads",
            "live" => "live-rooms",
            "discourse-patreon" => "filters",
            "discourse-rss-polling" => "feeds",
            "discourse-workflows" => "workflows",
          },
        ),
    )
  end
end
