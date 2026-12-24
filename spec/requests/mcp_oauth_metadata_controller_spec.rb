# frozen_string_literal: true

describe McpOauthMetadataController do
  before { SiteSetting.mcp_server_enabled = true }

  shared_examples "public OAuth metadata when login is required" do |endpoint:|
    before { SiteSetting.login_required = true }

    it "returns discovery metadata without a browser session" do
      get endpoint, headers: { "Accept" => "application/json" }

      expect(response.status).to eq(200)
      expect(response.parsed_body["scopes_supported"]).to eq(DiscourseMcp.registry.scopes)
    end

    it "returns not found when MCP is disabled" do
      SiteSetting.mcp_server_enabled = false

      get endpoint, headers: { "Accept" => "application/json" }

      expect(response.status).to eq(404)
    end
  end

  describe "#protected_resource" do
    context "for OAuth protected resource metadata" do
      include_examples "public OAuth metadata when login is required",
                       endpoint: "/.well-known/oauth-protected-resource/mcp"
    end

    it "advertises every registered scope in protected resource metadata" do
      get "/.well-known/oauth-protected-resource/mcp"

      expect(response.status).to eq(200)
      expect(response.parsed_body["scopes_supported"]).to eq(DiscourseMcp.registry.scopes)
    end
  end

  describe "#authorization_server" do
    context "for OAuth authorization server metadata" do
      include_examples "public OAuth metadata when login is required",
                       endpoint: "/.well-known/oauth-authorization-server"
    end

    context "for OpenID configuration metadata" do
      include_examples "public OAuth metadata when login is required",
                       endpoint: "/.well-known/openid-configuration"
    end

    it "advertises every registered scope in authorization server metadata" do
      get "/.well-known/oauth-authorization-server"

      expect(response.status).to eq(200)
      expect(response.parsed_body["scopes_supported"]).to eq(DiscourseMcp.registry.scopes)
    end

    it "advertises dynamic client registration only while it's allowed" do
      get "/.well-known/oauth-authorization-server"
      expect(response.parsed_body["registration_endpoint"]).to eq(
        "#{Discourse.base_url}/oauth2/mcp/register",
      )

      SiteSetting.mcp_oauth_dynamic_client_registration = false
      get "/.well-known/oauth-authorization-server"
      expect(response.parsed_body).not_to have_key("registration_endpoint")

      SiteSetting.mcp_oauth_dynamic_client_registration = true
      SiteSetting.mcp_oauth_client_id_metadata_policy = "disabled"
      get "/.well-known/oauth-authorization-server"
      expect(response.parsed_body).not_to have_key("registration_endpoint")
    end

    it "advertises client ID metadata documents by default" do
      get "/.well-known/oauth-authorization-server"

      expect(response.status).to eq(200)
      expect(response.parsed_body["client_id_metadata_document_supported"]).to eq(true)
    end

    it "does not advertise client ID metadata documents when clients must be pre-registered" do
      SiteSetting.mcp_oauth_client_id_metadata_policy = "disabled"

      get "/.well-known/oauth-authorization-server"

      expect(response.status).to eq(200)
      expect(response.parsed_body["client_id_metadata_document_supported"]).to eq(false)
    end

    it "advertises client ID metadata documents when approved domains may register clients" do
      SiteSetting.mcp_oauth_client_id_metadata_policy = "approved_domains"

      get "/.well-known/oauth-authorization-server"

      expect(response.status).to eq(200)
      expect(response.parsed_body["client_id_metadata_document_supported"]).to eq(true)
    end
  end
end
