# frozen_string_literal: true

RSpec.describe "Gamification admin plugin extras" do
  fab!(:admin)
  fab!(:moderator)
  fab!(:owners_only_group) do
    Fabricate(
      :group,
      name: "layoff-committee",
      full_name: "Q3 Reduction Planning",
      bio_raw: "Coordinates the Q3 headcount reduction.",
      visibility_level: Group.visibility_levels[:owners],
    )
  end
  fab!(:admins_group) { Group.find(Group::AUTO_GROUPS[:admins]) }
  fab!(:restricted_leaderboard) do
    Fabricate(
      :gamification_leaderboard,
      name: "Restricted",
      visible_to_groups_ids: [admins_group.id],
    )
  end

  before { SiteSetting.discourse_gamification_enabled = true }

  def gamification_plugin(plugins)
    plugins.find { |plugin| plugin["id"] == "discourse-gamification" }
  end

  describe "when signed in as a moderator" do
    before { sign_in(moderator) }

    it "hides the owners-only group from core group endpoints" do
      get "/groups/#{owners_only_group.name}.json"
      expect(response.status).to eq(404)

      get "/groups.json"
      expect(response.status).to eq(200)
      expect(response.parsed_body["groups"].map { |group| group["name"] }).not_to include(
        owners_only_group.name,
      )
    end

    it "excludes gamification extras from the plugin show response" do
      get "/admin/plugins/discourse-gamification.json"

      expect(response.status).to eq(200)
      expect(response.parsed_body).not_to have_key("extras")
    end

    it "excludes gamification extras from the plugins index response" do
      get "/admin/plugins.json"

      expect(response.status).to eq(200)
      plugin = gamification_plugin(response.parsed_body["plugins"])
      expect(plugin).to be_present
      expect(plugin).not_to have_key("extras")
    end

    it "cannot reach the administrator-only leaderboard configuration endpoints" do
      get "/admin/plugins/discourse-gamification/leaderboards.json"
      expect(response.status).to eq(403)

      get "/admin/plugins/discourse-gamification/leaderboards/#{restricted_leaderboard.id}.json"
      expect(response.status).to eq(403)
    end

    it "cannot read the restricted leaderboard" do
      get "/leaderboard/#{restricted_leaderboard.id}.json"
      expect(response.status).to eq(404)
    end
  end

  describe "when signed in as an admin" do
    before { sign_in(admin) }

    it "includes gamification extras with groups and leaderboards in the plugin show response" do
      get "/admin/plugins/discourse-gamification.json"

      expect(response.status).to eq(200)
      extras = response.parsed_body["extras"]
      expect(extras).to be_present
      expect(extras["gamification_groups"].map { |group| group["name"] }).to include(
        owners_only_group.name,
      )
      expect(extras["gamification_groups"].map { |group| group["full_name"] }).to include(
        "Q3 Reduction Planning",
      )
      expect(extras["gamification_leaderboards"].map { |lb| lb["id"] }).to include(
        restricted_leaderboard.id,
      )
      expect(extras["gamification_recalculate_scores_remaining"]).to be_present
    end

    it "includes gamification extras in the plugins index response" do
      get "/admin/plugins.json"

      expect(response.status).to eq(200)
      extras = gamification_plugin(response.parsed_body["plugins"])["extras"]
      expect(extras).to be_present
      expect(extras["gamification_groups"].map { |group| group["name"] }).to include(
        owners_only_group.name,
      )
    end

    context "when the plugin is disabled" do
      before { SiteSetting.discourse_gamification_enabled = false }

      it "omits gamification extras" do
        get "/admin/plugins/discourse-gamification.json"

        expect(response.status).to eq(200)
        expect(response.parsed_body).not_to have_key("extras")
      end
    end
  end

  describe "when signed in as a non-staff user" do
    fab!(:user)

    before { sign_in(user) }

    it "cannot reach the admin plugin endpoints" do
      get "/admin/plugins/discourse-gamification.json"
      expect(response.status).to eq(404)

      get "/admin/plugins.json"
      expect(response.status).to eq(404)
    end
  end
end
