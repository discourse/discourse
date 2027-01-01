# frozen_string_literal: true

RSpec.describe AdminRedirects do
  let(:entries) do
    [
      { "from" => "/admin/api/keys", "to" => "/admin/features/developers/api-keys/api-keys" },
      {
        "from" => "/admin/site_settings/category/all_results",
        "to" => "/admin/all-settings",
        "filter_words" => {
          "dependsOn" => "depends_on:",
        },
      },
      {
        "from" => "/admin/site_settings/category/:category_id",
        "to" => "/admin/all-settings?filter=category::category_id",
        "filter_words" => {
          "dependsOn" => "depends_on:",
        },
      },
      { "from" => "/admin/users/list/:filter", "to" => "/admin/features/members/users/:filter" },
    ]
  end

  before do
    described_class.reset!
    allow(described_class).to receive(:entries).and_return(entries)
  end

  after { described_class.reset! }

  it "redirects an old path, ignoring a trailing slash, and carries the query string" do
    expect(described_class.target_for("/admin/api/keys/", "username=sam&asc=true")).to eq(
      "/admin/features/developers/api-keys/api-keys?username=sam&asc=true",
    )
  end

  it "fills a target's segments and query from the old path's segments" do
    expect(described_class.target_for("/admin/users/list/staff")).to eq(
      "/admin/features/members/users/staff",
    )
    expect(described_class.target_for("/admin/site_settings/category/required")).to eq(
      "/admin/all-settings?filter=category%3Arequired",
    )
  end

  it "keeps backslashes in the old path's segments as they are" do
    expect(described_class.target_for('/admin/site_settings/category/a\\0b')).to eq(
      "/admin/all-settings?#{Rack::Utils.build_query(filter: 'category:a\\0b')}",
    )
  end

  it "prefers an exact entry and lets the visited query win over the target's" do
    expect(described_class.target_for("/admin/site_settings/category/all_results")).to eq(
      "/admin/all-settings",
    )
    expect(
      described_class.target_for("/admin/site_settings/category/required", "filter=title"),
    ).to eq("/admin/all-settings?filter=title")
  end

  it "turns filter words params into words of the filter" do
    expect(
      described_class.target_for(
        "/admin/site_settings/category/required",
        "dependsOn=chat_enabled&filter=title",
      ),
    ).to eq("/admin/all-settings?filter=depends_on%3Achat_enabled+title")
  end

  it "has no target for other paths" do
    expect(described_class.target_for("/admin/api/keys/12")).to be_nil
    expect(described_class.target_for("/admin/users/list")).to be_nil
    expect(described_class.target_for("/admin/users/list/")).to be_nil
  end

  describe ".page_target_for" do
    let(:entries) do
      [
        { "from" => "/admin/config/logo", "to" => "/admin/features/appearance/branding/logo" },
        { "from" => "/admin/api/keys", "to" => "/admin/features/developers/api-keys/api-keys" },
        { "from" => "/admin/old/:tab", "to" => "/admin/features/appearance/branding/:tab" },
        { "from" => "/admin/old-typed", "to" => "/admin/features/appearance/branding/logo?x=1" },
        {
          "from" => "/admin/old-types/:type",
          "to" => "/admin/features/spaces/discussion/categories?type=:type",
        },
        { "from" => "/admin/groups", "to" => "/admin/features/members/groups/all-groups" },
        {
          "from" => "/admin/customize/watched_words/action/:action_id",
          "to" => "/admin/features/moderation/watched-words/:action_id",
        },
        {
          "from" => "/admin/customize/themes",
          "to" => "/admin/features/appearance/themes-and-components/themes",
        },
        {
          "from" => "/admin/old-all-settings",
          "to" => "/admin/features/advanced/all-settings/settings",
        },
        { "from" => "/admin/old-mcp", "to" => "/admin/features/developers/mcp-server/overview" },
        {
          "from" => "/admin/old-mcp/:id",
          "to" => "/admin/features/developers/mcp-server/overview/:id",
        },
        { "from" => "/admin/badges/:id", "to" => "/admin/features/members/badges/badges/:id" },
        {
          "from" => "/admin/old-forms/:id",
          "to" => "/admin/features/community/composer/form-templates/:id",
        },
        {
          "from" => "/admin/old-flows-list/:id",
          "to" => "/admin/features/community/workflows/workflows/:id",
        },
        {
          "from" => "/admin/old-forms",
          "to" => "/admin/features/community/composer/form-templates",
        },
        { "from" => "/admin/old-live", "to" => "/admin/features/spaces/live/overview" },
        {
          "from" => "/admin/old-flows-list",
          "to" => "/admin/features/community/workflows/workflows",
        },
        {
          "from" => "/admin/old-sorted",
          "to" => "/admin/features/spaces/discussion/categories?type=a&sort=b",
        },
      ]
    end

    it "only has targets for feature tabs that list their settings in place" do
      expect(described_class.page_target_for("/admin/config/logo", "filter=x")).to eq(
        "/admin/features/appearance/branding/logo?filter=x",
      )
      expect(described_class.page_target_for("/admin/old/logo")).to eq(
        "/admin/features/appearance/branding/logo",
      )
      expect(described_class.page_target_for("/admin/old/nothing")).to be_nil
      expect(described_class.page_target_for("/admin/old-all-settings")).to be_nil
      expect(described_class.page_target_for("/admin/old-typed")).to be_nil
    end

    it "has targets for feature tabs that show a page in place" do
      expect(described_class.page_target_for("/admin/api/keys", "x=1")).to eq(
        "/admin/features/developers/api-keys/api-keys?x=1",
      )
      expect(described_class.page_target_for("/admin/old-mcp")).to eq(
        "/admin/features/developers/mcp-server/overview",
      )
      expect(described_class.page_target_for("/admin/groups", "filter=x")).to eq(
        "/admin/features/members/groups/all-groups?filter=x",
      )
      expect(
        described_class.page_target_for("/admin/customize/watched_words/action/flag", "filter=x"),
      ).to eq("/admin/features/moderation/watched-words/flag?filter=x")
      expect(
        described_class.page_target_for("/admin/customize/watched_words/action/nothing"),
      ).to be_nil
    end

    it "has targets for the detail pages served under such tabs" do
      expect(described_class.page_target_for("/admin/badges/5")).to eq(
        "/admin/features/members/badges/badges/5",
      )
      expect(described_class.page_target_for("/admin/old-forms/3")).to eq(
        "/admin/features/community/composer/form-templates/3",
      )
      expect(described_class.page_target_for("/admin/old-mcp/3")).to be_nil
      expect(described_class.page_target_for("/admin/old-flows-list/3")).to be_nil

      SiteSetting.enable_form_templates = false
      expect(described_class.page_target_for("/admin/old-forms/3")).to be_nil
    end

    it "has none for a tab hidden by its setting" do
      SiteSetting.enable_form_templates = false
      expect(described_class.page_target_for("/admin/old-forms")).to be_nil

      SiteSetting.enable_form_templates = true
      expect(described_class.page_target_for("/admin/old-forms")).to eq(
        "/admin/features/community/composer/form-templates",
      )
    end

    it "has targets for a plugin's Overview tab" do
      allow(described_class).to receive(:plugin_page_tabs).and_return(["live/overview"])

      expect(described_class.page_target_for("/admin/old-live")).to eq(
        "/admin/features/spaces/live/overview",
      )
      expect(described_class.page_target_for("/admin/old-flows-list")).to be_nil
    end

    it "only has targets with a query the tab reads" do
      expect(described_class.page_target_for("/admin/old-types/support", "x=1")).to eq(
        "/admin/features/spaces/discussion/categories?type=support&x=1",
      )
      expect(described_class.page_target_for("/admin/old-sorted")).to be_nil
    end

    it "sends the site settings pages to All settings, with their filter" do
      allow(described_class).to receive(:entries).and_call_original

      expect(described_class.page_target_for("/admin/site_settings", "dependsOn=x")).to eq(
        "/admin/all-settings?filter=depends_on%3Ax",
      )
      expect(described_class.page_target_for("/admin/site_settings/category/required")).to eq(
        "/admin/all-settings?filter=category%3Arequired",
      )
      expect(
        described_class.page_target_for("/admin/site_settings/category/all_results", "filter=t"),
      ).to eq("/admin/all-settings?filter=t")
      expect(described_class.page_target_for("/admin/search")).to be_nil
    end

    it "sends a link to one setting of an old settings page to All settings" do
      allow(described_class).to receive(:entries).and_call_original

      expect(described_class.page_target_for("/admin/config/spam", "filter=x&a=1")).to eq(
        "/admin/all-settings?filter=x",
      )
      expect(described_class.page_target_for("/admin/config/spam")).to eq(
        "/admin/features/moderation/spam/settings",
      )
    end

    it "has none for a tab whose own page edits its settings" do
      allow(described_class).to receive(:settings_page_tabs).and_return(["branding/logo"])

      expect(described_class.page_target_for("/admin/old/logo")).to be_nil
      expect(described_class.page_target_for("/admin/old/fonts")).to be_present
    end
  end

  describe ".tab_key" do
    it "finds a tab by its feature and tab, whatever the section" do
      expect(described_class.tab_key("/admin/features/appearance/branding/fonts")).to eq(
        "branding/fonts",
      )
      expect(described_class.tab_key("/admin/features/elsewhere/branding/fonts")).to eq(
        "branding/fonts",
      )
      expect(described_class.tab_key("/admin/features/appearance/branding")).to be_nil
      expect(described_class.tab_key("/admin/features/site/email-settings/templates/x")).to be_nil
    end
  end

  describe ".tab_path" do
    it "is a page's path to its tab segment" do
      expect(described_class.tab_path("/admin/features/site/email-settings/templates/x")).to eq(
        "/admin/features/site/email-settings/templates",
      )
      expect(described_class.tab_path("/admin/features/appearance/branding/fonts")).to eq(
        "/admin/features/appearance/branding/fonts",
      )
      expect(described_class.tab_path("/admin/config/logo")).to eq("/admin/config/logo")
    end
  end

  describe ".settings_page_tabs" do
    it "lists the plugin tabs whose own page edits their settings" do
      path = Rails.root.join("plugins/discourse-ai/plugin.rb").to_s
      plugin = Plugin::Instance.new(Plugin::Metadata.parse(File.read(path)), path)
      allow(Discourse).to receive(:plugins_sorted_by_name).and_return([plugin])

      expect(described_class.settings_page_tabs).to include("ai-helper/settings")
    end
  end

  describe "DETAIL_PAGES" do
    it "match the detail pages the app serves under feature tabs" do
      map = File.read(Rails.root.join("frontend/discourse/admin/routes/admin-route-map.js"))

      expect(described_class::DETAIL_PAGES).to match_array(
        map.scan(%r{path: "(/features/[^"]+)"}).flatten.map { "/admin#{_1}" },
      )
    end
  end

  describe ".plugin_page_tabs" do
    def plugin_named(name)
      path = Rails.root.join("plugins/#{name}/plugin.rb").to_s
      Plugin::Instance.new(Plugin::Metadata.parse(File.read(path)), path)
    end

    it "lists the plugin tabs that show their feature's Overview" do
      allow(Discourse).to receive(:plugins_sorted_by_name).and_return([plugin_named("live")])

      expect(described_class.plugin_page_tabs).to eq(["live/overview"])
      expect(described_class.settings_page_tabs).not_to include("live/overview")
    end

    it "lists the plugin tabs that switch their upcoming change on a card" do
      allow(Discourse).to receive(:plugins_sorted_by_name).and_return(
        [plugin_named("discourse-rewind")],
      )

      expect(described_class.plugin_page_tabs).to eq(["anniversaries/rewind"])
    end

    it "lists the plugin tabs that stand in for the page their route opens" do
      allow(Discourse).to receive(:plugins_sorted_by_name).and_return(
        [plugin_named("discourse-adplugin")],
      )

      expect(described_class.plugin_page_tabs).to eq(["ads/dfp-gam"])
    end
  end

  describe "PAGE_TABS" do
    it "match the app's tabs that show a page in place, with the query params they read" do
      forms = File.read(Rails.root.join("frontend/discourse/admin/lib/admin-ia-forms.gjs"))
      app =
        forms
          .scan(/"([\w-]+\/[\w-]+)": \{([^}]*)\}/)
          .select { |_, body| body.include?("embedsPage: true") }
          .to_h do |key, body|
            [key, body[/queryParams: \[([^\]]*)\]/, 1].to_s.scan(/"([^"]+)"/).flatten]
          end

      AdminFeatures.core[:features].each do |feature|
        (feature[:tabs] || []).each do |tab|
          app["#{feature[:item][:id]}/#{tab[:id]}"] = [] if tab[:overview]
        end
      end

      expect(described_class::PAGE_TABS).to eq(app.sort.to_h)
    end
  end

  describe "TAB_SETTINGS" do
    it "come from the tabs' `requires_setting` in config/admin_features.yml" do
      expect(described_class::TAB_SETTINGS).to eq(
        "composer/form-templates" => :enable_form_templates,
      )
    end

    it "name settings the app can read" do
      expect(SiteSetting.client_settings).to include(*described_class::TAB_SETTINGS.values)
    end
  end

  describe ".plugin_entries" do
    it "reads the redirects in a plugin's admin_features.yml" do
      path = Rails.root.join("plugins/discourse-oauth2-basic/plugin.rb").to_s
      plugin = Plugin::Instance.new(Plugin::Metadata.parse(File.read(path)), path)

      expect(described_class.plugin_entries([plugin])).to include(
        "from" => "/admin/config/login-and-authentication/oauth2",
        "to" => "/admin/features/login-and-authentication/single-sign-on/oauth2",
        "settings" => true,
        "plugin" => plugin.name,
      )
    end
  end

  describe "core's entries" do
    before { allow(described_class).to receive(:entries).and_call_original }

    let(:core) { YAML.safe_load_file(described_class::CORE_FILE)["redirects"] }

    it "have a target each, from paths only once" do
      expect(core).to all(include("from", "to"))
      expect(core.map { _1["from"] }).to eq(core.map { _1["from"] }.uniq)
    end
  end
end
