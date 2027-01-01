# frozen_string_literal: true

# Plugins section of today's admin sidebar with every bundled plugin enabled.
RSpec.describe "Admin sidebar with everything on" do
  include_context "with everything on"

  fab!(:admin)

  before do
    skip("needs LOAD_PLUGINS=1") if Discourse.plugins.empty?
    sign_in(admin)
  end

  def section_links(section)
    page.all(".sidebar-section[data-section-name='admin-#{section}'] .sidebar-section-link")
  end

  # parity: everything-on.sidebar.plugin-links.labels
  # parity: everything-on.sidebar.reports.data-explorer
  it "lists every plugin by its sidebar label and adds Data Explorer to Reports" do
    visit("/admin")
    PageObjects::Components::NavigationMenu::Sidebar.new.toggle_all_sections
    expect(page).to have_css(
      ".sidebar-section[data-section-name='admin-plugins'] .sidebar-section-link",
    )

    expect(section_links("plugins").map { |link| link.text.strip }).to eq(
      [
        "Installed plugins",
        "Affiliate",
        "AI",
        "Apple auth",
        "Assign",
        "Automation",
        "Blog",
        "Boards",
        "Cakeday",
        "Captcha",
        "Chat",
        "Chat Integrations",
        "Data Explorer",
        "Documentation",
        "Events",
        "Footnotes",
        "Gamification",
        "GitHub",
        "House Ads",
        "Insert date / time",
        "Lazy videos",
        "Live",
        "Login",
        "Login with Amazon",
        "Lti",
        "Math",
        "Microsoft auth",
        "Narrative bot",
        "OpenID Connect",
        "Patreon",
        "Policy",
        "Poll",
        "Post Voting",
        "Presence",
        "Reactions",
        "RSS Polling",
        "Solved",
        "Styleguide",
        "Subscriptions",
        "Suggested edits",
        "Templates",
        "Topic Voting",
        "User notes",
        "Workflows",
        "Zendesk",
      ],
    )
    expect(section_links("reports").map { |link| URI(link[:href]).path }).to eq(
      %w[/admin/reports /admin/plugins/discourse-data-explorer/queries],
    )
  end

  # Where plugins with a page of their own open; the others open their settings.
  let(:own_pages) do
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
    }
  end
  # Plugin pages that redirect to the feature tab their settings live on now.
  let(:redirected) { { "discourse-cakeday" => "/admin/features/community/anniversaries/cake-day" } }

  def open_plugin_pages(locations)
    locations.index_with do |location|
      visit("/admin/plugins/#{location}")
      expect(page).to have_current_path(%r{\A/admin/plugins/#{location}/})
      # A plugin page a feature tab opens shows the feature's header instead of its
      # own; a settings page standing for its feature's Settings tab shows that tab.
      expect(page).to have_css(".admin-plugin-config-page, .admin-feature-tab")
      expect(page).to have_css(
        ".admin-plugin-config-page .d-page-header__title, .admin-feature-item .d-page-header__title",
      )
      page.current_path.delete_prefix("/admin/plugins/#{location}/")
    end
  end

  # parity: everything-on.plugin-pages.render
  it "opens a plugin's own page on its first tab" do
    expect(open_plugin_pages(own_pages.keys)).to eq(own_pages)
  end

  # parity: everything-on.plugin-pages.render
  it "opens the other plugins' settings, or the feature tab they live on" do
    redirected.each do |location, target|
      visit("/admin/plugins/#{location}")
      expect(page).to have_current_path(target)
    end

    locations = Discourse.visible_plugins.filter_map { _1.full_admin_route&.dig(:location) }
    landings = open_plugin_pages(locations - redirected.keys - own_pages.keys)

    expect(landings.size).to be > 5
    expect(landings.values.uniq).to eq(%w[settings])
  end

  # parity: everything-on.plugin-pages.description
  it "embeds a tab's own plugin page in the tab layout, keeping its description" do
    visit("/admin/plugins/chat/hooks")
    expect(page).to have_css(
      ".admin-feature-item > .admin-feature-tab > .admin-feature-tab__page-embed.--own-page",
    )
    expect(page).to have_no_css(".admin-feature-tab__page-embed .d-page-subheader__title")
    expect(page).to have_css(".d-page-subheader__description", text: "/hooks/:key")

    visit("/admin/plugins/discourse-ai/ai-tools")
    expect(page).to have_css(".d-page-subheader__description a", text: "Learn more")
  end

  it "shows a plugin's settings page as its feature's Settings tab" do
    visit("/admin/plugins/discourse-chat-integration/settings")
    expect(page).to have_css(".admin-feature-item .admin-feature-tab[data-tab-id='settings']")
    expect(page).to have_no_css(".admin-plugin-config-page")
    expect(page).to have_no_css("[data-setting='chat_integration_slack_enabled']")
  end
end
