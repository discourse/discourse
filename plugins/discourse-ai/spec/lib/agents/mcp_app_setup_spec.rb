# frozen_string_literal: true

RSpec.describe DiscourseAi::Agents::McpAppSetup do
  fab!(:admin)

  before { enable_current_plugin }

  describe ".app_steps" do
    it "has steps for every app, with the site's MCP URL filled in" do
      described_class::APPS.each do |app|
        expect(described_class.app_steps(app, site_name: "Acme Forum")).to include(
          DiscourseMcp.resource_url,
        )
        expect(described_class.app_name(app)).to be_present
      end
    end
  end

  describe ".connections" do
    it "says whether each connected app has the scopes a task needs" do
      client =
        McpOauthClient.create!(
          client_id: "claude-client",
          name: "Claude",
          registration_type: "pre_registered",
          trust_state: "approved",
          redirect_uris: ["http://127.0.0.1/callback"],
        )
      authorization =
        McpOauthAuthorization.create!(
          user: admin,
          client:,
          resource: DiscourseMcp.resource_url,
          consented_at: Time.zone.now,
          status: "active",
        )
      authorization.scope_records.create!(name: DiscourseMcp::Scopes::THEMES_READ)

      expect(
        described_class.connections(admin, scopes: [DiscourseMcp::Scopes::THEMES_READ]),
      ).to contain_exactly(a_hash_including(app: "Claude", has_scopes: true))
      expect(
        described_class.connections(admin, scopes: [DiscourseMcp::Scopes::THEMES_WRITE]),
      ).to contain_exactly(a_hash_including(app: "Claude", has_scopes: false))
    end
  end

  describe ".suggest_connection?" do
    before { SiteSetting.mcp_server_enabled = true }

    it "suggests connecting an app to an admin who hasn't" do
      expect(described_class.suggest_connection?(admin)).to eq(true)
    end

    def approve_app(user)
      client =
        McpOauthClient.create!(
          client_id: "claude-client",
          name: "Claude",
          registration_type: "pre_registered",
          trust_state: "approved",
          redirect_uris: ["http://127.0.0.1/callback"],
        )
      McpOauthAuthorization.create!(
        user:,
        client:,
        resource: DiscourseMcp.resource_url,
        consented_at: Time.zone.now,
        status: "active",
      )
    end

    it "stops once the admin has connected an app" do
      authorization = approve_app(admin)
      McpOauthAccessToken.create!(
        authorization:,
        client: authorization.client,
        user: admin,
        token_hash: SecureRandom.hex,
        resource: DiscourseMcp.resource_url,
        scopes: [],
        grant_version: authorization.grant_version,
        expires_at: 1.hour.from_now,
      )

      expect(described_class.suggest_connection?(admin)).to eq(false)
    end

    it "keeps suggesting it when an approved app never finished signing in" do
      approve_app(admin)

      expect(described_class.suggest_connection?(admin)).to eq(true)
    end

    it "suggests it while the server is off, since an admin can turn it on" do
      SiteSetting.mcp_server_enabled = false

      expect(described_class.suggest_connection?(admin)).to eq(true)
    end

    it "doesn't suggest it when a global setting keeps the server off" do
      SiteSetting.mcp_server_enabled = false
      SiteSetting.stubs(:shadowed_settings).returns(Set[:mcp_server_enabled])

      expect(described_class.suggest_connection?(admin)).to eq(false)
    end

    it "doesn't suggest it to moderators" do
      expect(described_class.suggest_connection?(Fabricate(:moderator))).to eq(false)
    end
  end
end
