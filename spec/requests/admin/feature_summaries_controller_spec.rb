# frozen_string_literal: true

RSpec.describe Admin::FeatureSummariesController do
  fab!(:admin)
  fab!(:moderator)
  fab!(:user)

  def summary(feature = "mcp-server")
    get "/admin/feature-summaries/#{feature}.json"
    response.parsed_body
  end

  describe "#show" do
    it "is only for admins unless the feature is open to moderators" do
      sign_in(moderator)
      get "/admin/feature-summaries/mcp-server.json"
      expect(response.status).to eq(404)

      sign_in(user)
      get "/admin/feature-summaries/mcp-server.json"
      expect(response.status).to eq(404)
    end

    it "shows moderators a summary of a feature they can see" do
      summary_class =
        Class.new(AdminFeatureSummaries::Base) do
          def self.moderator? = true
          def as_json(*) = { status: { state: "on", label: "On" } }
        end
      stub_const(Object, "TestModeratorSummary", summary_class) do
        AdminFeatureSummaries.register("test-feature", "TestModeratorSummary")
        sign_in(moderator)

        expect(summary("test-feature")).to eq("status" => { "state" => "on", "label" => "On" })
      ensure
        AdminFeatureSummaries.unregister("test-feature")
      end
    end

    it "is not found for a feature without a summary" do
      sign_in(admin)
      get "/admin/feature-summaries/branding.json"
      expect(response.status).to eq(404)
    end
  end

  describe "MCP server" do
    before { sign_in(admin) }

    def clients_count = summary.dig("numbers", 1, "items", 0, "value")

    def client_step
      summary["checklist"].find { _1["label"] == I18n.t("mcp.admin.client_registered") }
    end

    it "leaves on/off to the header's switch" do
      SiteSetting.mcp_server_enabled = true
      expect(summary).not_to have_key("status")

      SiteSetting.mcp_server_enabled = false
      expect(summary).not_to have_key("status")
    end

    it "shows the endpoint, numbers and setup steps" do
      SiteSetting.mcp_server_enabled = false

      expect(summary["facts"].first).to include(
        "value" => DiscourseMcp.resource_url,
        "copy" => true,
      )
      expect(summary["checklist"].pluck("label", "url")).to contain_exactly(
        [I18n.t("mcp.admin.site_enabled"), "/admin/features/mcp-server/settings"],
        [I18n.t("mcp.admin.primitives_enabled"), "/admin/features/mcp-server/capabilities"],
        [I18n.t("mcp.admin.client_registered"), "/admin/features/mcp-server/oauth-clients"],
      )
      expect(clients_count).to eq(0)
    end

    # parity: mcp.index.overview.catalog.json
    it "counts what is exposed and available, and ticks off that something is" do
      search = DiscourseMcp.registry.find(:tool, "discourse_search")
      McpPrimitive.create!(kind: "tool", identifier: search.identifier, enabled: true)
      McpPrimitive.create!(kind: "tool", identifier: "from_a_removed_plugin", enabled: true)
      McpPrimitive.create!(
        kind: "tool",
        identifier: "discourse_read_topic",
        enabled: true,
        emergency_blocked: true,
      )

      overview = summary
      catalog = overview["numbers"].first["items"].to_h { [_1["label"], _1["value"]] }

      expect(catalog.values).to eq([1, 0, 0, JSON.generate(search.input_schema).bytesize])
      expect(overview["checklist"]).to include(
        include("label" => I18n.t("mcp.admin.primitives_enabled"), "complete" => true),
      )
    end

    it "counts dynamically registered clients only after authorization or admin management while enabled" do
      register = ->(name) do
        registration =
          DiscourseMcp::OAuth::ClientRegistration.register!(
            "client_name" => name,
            "redirect_uris" => ["https://agent.example.com/callback"],
          )
        McpOauthClient.find_by!(client_id: registration[:client_id])
      end
      register.("Abandoned")

      expect(clients_count).to eq(0)
      expect(client_step["complete"]).to eq(false)

      McpOauthAuthorization.create!(
        user: admin,
        client: register.("Authorized"),
        resource: DiscourseMcp.resource_url,
        consented_at: Time.zone.now,
        status: "active",
      )
      register.("Managed").update_registration!(name: "Admin managed")

      expect(clients_count).to eq(2)
      expect(client_step["complete"]).to eq(true)

      SiteSetting.mcp_oauth_dynamic_client_registration = false

      expect(clients_count).to eq(0)
    end
  end

  describe "Backups" do
    before { sign_in(admin) }

    it "says whether backups run, where they go and lists the latest" do
      SiteSetting.backup_frequency = 3
      store = BackupRestore::BackupStore.create
      store.stubs(:files).returns(
        [BackupFile.new(filename: "site-2026.tar.gz", size: 2048, last_modified: 1.day.ago)],
      )
      store.stubs(:stats).returns(used_bytes: 2048, free_bytes: nil, count: 1)
      BackupRestore::BackupStore.stubs(:create).returns(store)

      expect(summary("backups")).to include(
        "status" => {
          "state" => "on",
          "label" => I18n.t("admin_feature_summaries.backups.status.automatic", count: 3),
        },
        "facts" => [
          {
            "label" => I18n.t("admin_feature_summaries.backups.location"),
            "value" => I18n.t("admin_feature_summaries.backups.locations.local"),
          },
        ],
      )
      expect(summary("backups").dig("numbers", 0, "items").pluck("formatted")).to eq([nil, "2 KB"])
      expect(summary("backups").dig("activity", "items", 0, "label")).to eq("site-2026.tar.gz")
    end

    it "says when backups are off" do
      SiteSetting.enable_backups = false

      expect(summary("backups").dig("status", "state")).to eq("off")
    end
  end

  describe "Problem checks" do
    it "counts problems by priority, for moderators too" do
      Fabricate(:admin_notice, identifier: "one", priority: "high")
      Fabricate(:admin_notice, identifier: "two", priority: "low")
      Fabricate(:admin_notice, identifier: "three", priority: "low")
      sign_in(moderator)

      expect(summary("problem-checks")["status"]).to eq(
        "state" => "error",
        "label" => I18n.t("admin_feature_summaries.problem_checks.status.problems", count: 3),
      )
      expect(summary("problem-checks").dig("numbers", 0, "items").pluck("value")).to eq([1, 2])
    end

    it "is all clear without problems" do
      sign_in(admin)

      expect(summary("problem-checks").dig("status", "state")).to eq("on")
    end
  end
end
