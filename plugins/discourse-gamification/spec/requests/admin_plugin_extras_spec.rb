# frozen_string_literal: true

RSpec.describe "Gamification admin plugin extras" do
  fab!(:admin)
  fab!(:moderator)
  fab!(:owners_only_group) { Fabricate(:group, visibility_level: Group.visibility_levels[:owners]) }
  fab!(:restricted_leaderboard) do
    Fabricate(:gamification_leaderboard, visible_to_groups_ids: [Group::AUTO_GROUPS[:admins]])
  end

  before do
    SiteSetting.discourse_gamification_enabled = true
    GitRepo.any_instance.stubs(:latest_local_commit).returns(nil)
  end

  def gamification_plugin(plugins)
    plugins.find { |plugin| plugin["id"] == "discourse-gamification" }
  end

  # parity: plugin-gamification.extras.omits-gamification-extras-plugin-responses
  it "omits gamification extras from admin plugin responses for moderators" do
    sign_in(moderator)

    get "/admin/plugins/discourse-gamification.json"
    expect(response.status).to eq(200)
    expect(response.parsed_body).not_to have_key("extras")

    get "/admin/plugins.json"
    expect(response.status).to eq(200)
    plugin = gamification_plugin(response.parsed_body["plugins"])
    expect(plugin).to be_present
    expect(plugin).not_to have_key("extras")
  end

  # parity: plugin-gamification.extras.includes-gamification-extras-plugin-responses
  it "includes gamification extras in admin plugin responses for admins" do
    sign_in(admin)

    get "/admin/plugins/discourse-gamification.json"
    expect(response.status).to eq(200)
    extras = response.parsed_body["extras"]
    expect(extras["gamification_groups"].map { |group| group["name"] }).to include(
      owners_only_group.name,
    )
    expect(extras["gamification_leaderboards"].map { |leaderboard| leaderboard["id"] }).to include(
      restricted_leaderboard.id,
    )
    expect(extras["gamification_recalculate_scores_remaining"]).to be_present

    get "/admin/plugins.json"
    expect(response.status).to eq(200)
    index_extras = gamification_plugin(response.parsed_body["plugins"])["extras"]
    expect(index_extras["gamification_groups"].map { |group| group["name"] }).to include(
      owners_only_group.name,
    )
    expect(
      index_extras["gamification_leaderboards"].map { |leaderboard| leaderboard["id"] },
    ).to include(restricted_leaderboard.id)
  end

  # parity: plugin-gamification.extras.omits-gamification-extras-plugin-disabled
  it "omits gamification extras for admins when the plugin is disabled" do
    SiteSetting.discourse_gamification_enabled = false
    sign_in(admin)

    get "/admin/plugins/discourse-gamification.json"
    expect(response.status).to eq(200)
    expect(response.parsed_body).not_to have_key("extras")
  end

  # parity: plugin-gamification.extras.omits-gamification-extras-serialized-without
  it "omits gamification extras when serialized without a scope" do
    plugin = Discourse.plugins_by_name["discourse-gamification"]
    serialized = AdminPluginSerializer.new(plugin, root: false).as_json

    expect(serialized).not_to have_key(:extras)
  end
end
