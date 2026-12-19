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

    it "shows the endpoint, numbers and setup steps" do
      SiteSetting.mcp_server_enabled = false

      expect(summary["status"]).to include("state" => "off")
      expect(summary["facts"].first).to include(
        "value" => DiscourseMcp.resource_url,
        "copy" => true,
      )
      expect(summary["checklist"].pluck("label")).to contain_exactly(
        I18n.t("mcp.admin.site_enabled"),
        I18n.t("mcp.admin.primitives_enabled"),
        I18n.t("mcp.admin.client_registered"),
      )
      expect(clients_count).to eq(0)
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
end
