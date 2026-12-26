# frozen_string_literal: true

RSpec.describe AdminFeatureData do
  fab!(:admin)
  fab!(:moderator)

  let(:plugin) { Plugin::Instance.new(Plugin::Metadata.parse("# name: sample-plugin")) }
  let(:declared) { { features: [], tabs: [] } }

  before do
    plugin.stubs(:admin_features).returns(declared)
    Discourse.stubs(:plugins_sorted_by_name).returns([plugin])
  end

  def admin_ia(user = admin)
    described_class.as_json(user.guardian)["adminIa"]
  end

  def ids_in(section)
    admin_ia["features"].filter_map { _1.dig("item", "id") if _1["section"] == section }
  end

  def tab_ids(item_id, user = admin)
    admin_ia(user)["features"].find { _1.dig("item", "id") == item_id }["tabs"].map { _1["id"] }
  end

  describe "placing plugins' features" do
    let(:declared) do
      {
        features: [
          { section: "community", item: { id: "last-one" } },
          { section: "community", after: "first-one", item: { id: "second-one" } },
          { section: "community", after: "composer", item: { id: "first-one" } },
          { section: "community", before: "composer", item: { id: "before-composer" } },
          { section: "no-such-section", item: { id: "unplaced" } },
        ],
        tabs: [],
      }
    end

    it "puts them after or before the feature they name, following chains, else last" do
      community = ids_in("community")

      expect(community.last).to eq("last-one")
      expect(community.index("before-composer") + 1).to eq(community.index("composer"))
      expect(community[community.index("composer") + 1, 2]).to eq(%w[first-one second-one])
      expect(admin_ia["features"].last).to include(
        "section" => "no-such-section",
        "item" => {
          "plugin" => "sample-plugin",
          "id" => "unplaced",
        },
      )
    end
  end

  describe "placing plugins' tabs" do
    let(:declared) do
      {
        features: [],
        tabs: [
          { section: "community", item: "composer", tab: { id: "at-the-end" } },
          { section: "community", item: "composer", after: "formatting", tab: { id: "after-one" } },
          { section: "members", item: "users", tab: { id: "notes", moderator: true } },
        ],
      }
    end

    it "puts them after the tab they name, else last, naming their plugin" do
      tabs = tab_ids("composer")
      composer = admin_ia["features"].find { _1.dig("item", "id") == "composer" }

      expect(tabs.last).to eq("at-the-end")
      expect(tabs[tabs.index("formatting") + 1]).to eq("after-one")
      expect(composer["tabs"].find { _1["id"] == "at-the-end" }).to eq(
        "plugin" => "sample-plugin",
        "id" => "at-the-end",
      )
    end

    it "shows moderators a plugin's moderator tab on a feature they can use" do
      expect(tab_ids("users", moderator)).to include("notes")
      expect(tab_ids("users", moderator)).not_to include("settings")
    end
  end

  describe "tab settings" do
    let(:declared) do
      {
        features: [
          {
            section: "community",
            item: {
              id: "with-settings",
            },
            tabs: [{ id: "settings", settings: ["title"] }, { id: "empty" }],
          },
        ],
        tabs: [],
      }
    end

    it "marks the tabs that show settings, placed on them or listed" do
      features = admin_ia["features"].index_by { _1.dig("item", "id") }

      expect(features["with-settings"]["tabs"]).to eq(
        [
          { "id" => "settings", "settings" => ["title"], "hasSettings" => true },
          { "id" => "empty" },
        ],
      )
      expect(features["branding"]["tabs"].find { _1["id"] == "logo" }).to include(
        "hasSettings" => true,
      )
    end

    it "splits Branding's images over its Logo, Mobile and Email & social tabs" do
      tabs = admin_ia["features"].find { _1.dig("item", "id") == "branding" }["tabs"]

      expect(tabs.map { _1["id"] }.first(3)).to eq(%w[logo mobile email-and-social])
      expect(tabs.first(3)).to all(include("hasSettings" => true))
      expect(SiteSetting.admin_tab_settings).to include(
        "branding/logo" => include("common" => %w[logo logo_small logo_dark large_icon favicon]),
        "branding/mobile" => include("common" => %w[mobile_logo]),
        "branding/email-and-social" => {
          "common" => %w[digest_logo opengraph_image x_summary_large_image],
        },
      )
    end

    it "splits About your site's General tab into Community and Organization" do
      tabs = admin_ia["features"].find { _1.dig("item", "id") == "about-your-site" }["tabs"]

      expect(tabs.map { _1["id"] }.first(2)).to eq(%w[community organization])
      expect(tabs.first(2)).to all(include("hasSettings" => true))
      expect(SiteSetting.admin_tab_settings).to include(
        "about-your-site/community" => {
          "common" => %w[title site_description short_site_description],
          "form" => %w[
            about_page_hidden_groups
            about_page_extra_groups
            about_page_extra_groups_initial_members
            about_page_extra_groups_order
            about_page_extra_groups_show_description
          ],
        },
        "about-your-site/organization" => {
          "common" => %w[contact_email contact_url site_contact_username company_name company_url],
          "form" => %w[site_contact_group_name],
        },
      )
      expect(SiteSetting.admin_tab_settings).not_to have_key("about-your-site/general")
    end

    it "shows settings on About your site's Advanced tab, which has none placed on it" do
      tabs = admin_ia["features"].find { _1.dig("item", "id") == "about-your-site" }["tabs"]

      expect(tabs.last).to eq("id" => "advanced", "advanced" => true, "hasSettings" => true)
      expect(SiteSetting.admin_tab_settings).not_to have_key("about-your-site/advanced")
      expect(SiteSetting.admin_tab_settings["about-your-site/site-admin"]["advanced"]).to include(
        "svg_icon_subset",
      )
    end
  end

  describe "moderators' view" do
    let(:declared) do
      {
        features: [
          { section: "community", item: { id: "admins-only" } },
          {
            section: "community",
            item: {
              id: "for-moderators",
              moderator: true,
            },
            tabs: [{ id: "list", moderator: true }, { id: "settings" }],
          },
        ],
        tabs: [],
      }
    end

    it "keeps only the features and tabs moderators can use, and Overviews they see" do
      features = admin_ia(moderator)["features"]
      ids = features.map { _1.dig("item", "id") }

      expect(ids).to include("for-moderators", "review", "problem-checks")
      expect(ids).not_to include("admins-only", "themes-and-components")
      expect(tab_ids("for-moderators", moderator)).to eq(["list"])
      expect(tab_ids("problem-checks", moderator)).to eq(%w[overview problems])
    end

    it "gives admins everything" do
      expect(tab_ids("for-moderators")).to eq(%w[list settings])
      expect(ids_in("community")).to include("admins-only")
    end
  end
end
