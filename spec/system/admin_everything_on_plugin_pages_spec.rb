# frozen_string_literal: true

RSpec.describe "Plugin admin pages with everything on" do
  include_context "with everything on"

  fab!(:admin)

  before do
    skip("needs LOAD_PLUGINS=1") if Discourse.plugins.empty?
    sign_in(admin)
  end

  # Plugins whose page redirects to the feature or settings that replaced it.
  let(:moved_plugins) do
    locations = Discourse.visible_plugins.filter_map { _1.full_admin_route&.dig(:location) }
    locations.select { AdminRedirects.target_for("/admin/plugins/#{_1}") }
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

  # The tab each plugin's page opens, having checked that it's inside a
  # feature (but for `unframed`) with at most one primary action.
  def open_plugin_pages(locations, unframed: [])
    locations.index_with do |location|
      visit("/admin/plugins/#{location}")
      expect(page).to have_current_path(%r{\A/admin/plugins/#{location}/})
      expect(page).to have_css(".d-page-header__title")
      if unframed.include?(location)
        expect(page).to have_css(".d-breadcrumbs__item:nth-child(3)")
      else
        expect(page).to have_css(".admin-feature-item"), location
        # A plugin in a shared tab (Footnote in Composer › Formatting) is a
        # page under it, named by its last crumb and its heading.
        shared = ".admin-plugin-settings__shared-tab-heading"
        title =
          if page.has_css?(shared, wait: 0)
            "#{shared} .d-page-subheader__title"
          else
            ".admin-feature-item__name"
          end
        expect(page).to have_css(".d-breadcrumbs__item:last-child", exact_text: find(title).text)
      end
      expect(page.all("#main-outlet .btn-primary", wait: 0).size).to be <= 1, location
      page.current_path.delete_prefix("/admin/plugins/#{location}/")
    end
  end

  it "opens what replaced a plugin's page" do
    expect(moved_plugins).to include("discourse-cakeday", "discourse-apple-auth")

    moved_plugins.each do |location|
      visit("/admin/plugins/#{location}")
      expect(page).to have_css(".d-page-header__title")
      expect(page).to have_current_path(AdminRedirects.target_for("/admin/plugins/#{location}"))
    end
  end

  # parity: everything-on.plugin-pages.render
  # Automation is left out of the navigation on purpose (PM post 213): reached
  # only from Advanced › Plugins, so its pages keep their own trail.
  it "opens a plugin's own page on its first tab, inside a feature" do
    expect(open_plugin_pages(own_pages.keys, unframed: %w[automation])).to eq(own_pages)
  end

  # parity: everything-on.plugin-pages.render
  it "opens the other plugins' settings, inside a feature" do
    locations = Discourse.visible_plugins.filter_map { _1.full_admin_route&.dig(:location) }
    landings = open_plugin_pages(locations - moved_plugins - own_pages.keys)

    expect(landings.size).to be > 5
    expect(landings.values.uniq).to eq(%w[settings])

    visit("/admin/plugins/#{landings.keys.first}/settings?filter=x")
    expect(page).to have_current_path("/admin/all-settings?filter=x")
  end

  # parity: everything-on.plugin-pages.crumbs
  it "ends the trail with the feature on a tab's own plugin page" do
    %w[ai-llms ai-secrets ai-tools ai-usage ai-logs].each do |tab|
      visit("/admin/plugins/discourse-ai/#{tab}")
      expect(page).to have_css(".admin-feature-item")
      expect(page).to have_css(".d-breadcrumbs__item", count: 3)
      expect(page).to have_css(".d-breadcrumbs__item:last-child", exact_text: "LLMs & usage")
    end
  end

  # parity: everything-on.plugin-pages.description
  # parity: plugin-chat.incoming-webhooks.instructions
  # parity: plugin-ai.tools.list.description
  it "keeps a tab's own plugin page description" do
    visit("/admin/plugins/chat/hooks")
    expect(page).to have_css(".admin-feature-tab > .admin-feature-tab__page-embed.--own-page")
    expect(page).to have_no_css(".admin-feature-tab__page-embed .d-page-subheader__title")
    expect(page).to have_css(".d-page-subheader__description", text: "/hooks/:key")

    visit("/admin/plugins/discourse-ai/ai-tools")
    expect(page).to have_css(".d-page-subheader__description a", text: "Learn more")
  end

  it "shows a plugin's settings page as its feature's Settings tab" do
    visit("/admin/plugins/discourse-chat-integration/settings")
    expect(page).to have_css(".admin-feature-tab .admin-settings-form")
    expect(page).to have_css("[data-name='chat_integration_delay_seconds']")
    expect(page).to have_no_css("[data-setting='chat_integration_slack_enabled']")
  end

  # A plugin tab whose route isn't loaded drops out silently (admin-ia-routes.js).
  it "has every plugin tab's route loaded" do
    visit("/admin")
    expect(page).to have_css(".admin-home, .d-page-header")
    routes = page.evaluate_script(<<~JS)
      (() => {
        const router = Discourse.__container__.lookup("service:router");
        const adminIa = require("discourse/lib/preload-store").default.get("adminIa");
        return adminIa.features.flatMap(({ item, tabs }) =>
          (tabs ?? [])
            .filter((tab) => tab.route && (tab.plugin || item.plugin))
            .map((tab) => {
              let loaded = true;
              try {
                router.urlFor(tab.route, ...(tab.routeModels ?? []));
              } catch {
                loaded = false;
              }
              return [`${item.id}/${tab.id}: ${tab.route}`, loaded];
            })
        );
      })()
    JS

    expect(routes.size).to be > 20
    expect(routes.reject(&:last).map(&:first)).to eq([])
  end

  # The tab rules QUnit checks over core's map (admin-ia-coherence-test.js),
  # over what admins see with every plugin's features placed in it.
  it "keeps the tab rules on every feature, plugins' too" do
    visit("/admin")
    expect(page).to have_css(".admin-home, .d-page-header")
    breaks = page.evaluate_script(<<~JS)
      (() => {
        const { adminIaSections } = require("discourse/admin/lib/admin-ia-registry");
        const { adminIaRuleBreaks } = require("discourse/admin/lib/admin-ia-rules");
        return adminIaRuleBreaks(adminIaSections().flatMap((section) => section.items));
      })()
    JS

    # Plugins' own pages open in their feature (checked above).
    expect(breaks.except("opensElsewhere")).to eq(
      "noDenseListFirst" => [],
      "advancedLastForAdmins" => [],
      "noLinkTabs" => [],
      "jumpsOut" => [],
      "comingSoon" => %w[invites domain],
    )
  end

  # R12: moderator flags (config/admin_features.yml, core's and plugins') name
  # only tabs whose pages the server serves moderators.
  it "opens every tab the navigation gives moderators inside its feature" do
    sign_in(Fabricate(:moderator))
    visit("/admin")
    expect(page).to have_css(".admin-home")
    urls = page.evaluate_script(<<~JS)
      (() => {
        const { visibleAdminIaSections } = require("discourse/admin/lib/admin-ia-registry");
        const { featureTabUrl } = require("discourse/admin/lib/admin-ia-feature-route");
        const user = Discourse.__container__.lookup("service:current-user");
        return visibleAdminIaSections(user).flatMap((section) =>
          section.items
            .filter((item) => !item.shortcut)
            .flatMap((item) => item.tabs.map((tab) => featureTabUrl({ section, item, tab })))
        );
      })()
    JS

    expect(urls.size).to be >= 20
    failing =
      urls.reject do |url|
        visit(url)
        page.has_css?(".admin-feature-item") &&
          page.has_no_css?(".dialog-body, .error-page", wait: 0)
      end
    expect(failing).to eq([])
  end

  # P2: plugins declare their tabs' forms (admin_features.yml) and components.
  it "renders the forms and components plugins declare for their tabs" do
    visit("/admin/features/ads/adbutler")
    expect(page).to have_css("[data-group='post_bottom'] [data-name='adbutler_nth_post']")

    visit("/admin/features/anniversaries/rewind")
    expect(page).to have_css(".admin-feature-upcoming-change [data-name='enabled']")

    visit("/admin/features/styleguide")
    expect(page).to have_css(".admin-feature-link-card a[href='/styleguide']")
  end

  it "keeps settings an AI editor shows off the feature's Advanced tab" do
    visit("/admin/features/search/advanced")
    expect(page).to have_css("[data-setting='ai_ask_ai_external_sources']")
    expect(page).to have_no_css("[data-setting='ai_discover_agent']")

    visit("/admin/features/spam/advanced")
    expect(page).to have_css("[data-setting='ai_spam_detection_max_trust_level']")
    expect(page).to have_no_css("[data-setting='ai_spam_detection_enabled']")
  end

  # parity: everything-on.plugin-pages.shared-tab
  it "names a plugin whose settings sit in a shared tab" do
    visit("/admin/plugins/footnote/settings")
    expect(page).to have_css(".admin-feature-item__name", exact_text: "Composer")
    expect(page).to have_css(
      ".admin-plugin-settings__shared-tab-heading .d-page-subheader__title",
      exact_text: "Footnotes",
    )
    expect(page).to have_css(".d-breadcrumbs__item:last-child", exact_text: "Footnotes")
    expect(page).to have_title(/\AFootnotes - Formatting - Composer - Admin - /)
  end

  it "shows the sidebar's sections and features in the same order in All settings" do
    visit("/admin/all-settings")
    expect(page).to have_css(".admin-all-settings__group")
    sidebar =
      page
        .all(".sidebar-section-nested")
        .to_h do |group|
          if group.has_no_css?(".sidebar-section-link", wait: 0)
            group.find(".sidebar-section-header-toggle[aria-expanded='false']").click
          end
          links = group.all(".sidebar-section-link", minimum: 1)
          [
            group.find(".sidebar-section-header-link").text,
            links.map { _1["data-link-name"][/feature_(.+)/, 1] },
          ]
        end
    all_settings =
      page
        .all(".admin-all-settings__section")
        .to_h do |section|
          [
            section.find(".admin-all-settings__section-title").text,
            section.all(".admin-all-settings__group").map { _1["data-group"] },
          ]
        end
    all_settings.delete(I18n.t("admin_js.admin.new_navigation.all_settings.outside_features"))

    expect(all_settings.keys).to eq(sidebar.keys & all_settings.keys)
    all_settings.each do |section, features|
      listed = features - AdminFeatures.core[:hidden]
      expect(listed).to eq(sidebar[section] & listed), section
    end
  end
end
