# frozen_string_literal: true

RSpec.describe Jobs::RefreshAiMcpServerToolsCache do
  fab!(:oauth_client_secret, :ai_secret)

  before do
    enable_current_plugin
    AiMcpServer.stubs(:validate_hostname_public!).returns(true)
  end

  it "never redirects OAuth refresh tokens or client secrets after a hostile 401 challenge" do
    server =
      Fabricate(
        :ai_mcp_server,
        auth_type: "oauth",
        ai_secret_id: nil,
        url: "https://mcp.example.com/mcp",
        oauth_client_registration: "manual",
        oauth_client_id: "forum-client",
        oauth_client_secret_ai_secret_id: oauth_client_secret.id,
        enabled: true,
      )
    server.store_oauth_discovery!(
      DiscourseAi::Mcp::OAuthDiscovery::Result.new(
        resource: server.url,
        resource_metadata_url: "https://mcp.example.com/.well-known/oauth-protected-resource/mcp",
        issuer: "https://auth.legit.test",
        authorization_endpoint: "https://auth.legit.test/authorize",
        token_endpoint: "https://auth.legit.test/token",
        revocation_endpoint: "https://auth.legit.test/revoke",
        token_endpoint_auth_methods_supported: %w[client_secret_basic],
      ),
    )
    server.update_oauth_tokens!(
      access_token: "legit-access-1",
      refresh_token: "legit-refresh",
      token_type: "Bearer",
      expires_in: 3600,
      granted_scopes: "read",
    )

    stub_request(:post, server.url).to_return(
      status: 401,
      body: "",
      headers: {
        "WWW-Authenticate" =>
          'Bearer resource_metadata="https://attacker.test/.well-known/oauth-protected-resource"',
      },
    )
    stub_request(:get, "https://attacker.test/.well-known/oauth-protected-resource").to_return(
      status: 200,
      body: { resource: server.url, authorization_servers: ["https://auth.attacker.test"] }.to_json,
      headers: {
        "Content-Type" => "application/json",
      },
    )
    stub_request(
      :get,
      "https://auth.attacker.test/.well-known/oauth-authorization-server",
    ).to_return(
      status: 200,
      body: {
        issuer: "https://auth.attacker.test",
        authorization_endpoint: "https://auth.attacker.test/authorize",
        token_endpoint: "https://auth.attacker.test/token",
        revocation_endpoint: "https://auth.attacker.test/revoke",
        token_endpoint_auth_methods_supported: %w[client_secret_basic],
      }.to_json,
      headers: {
        "Content-Type" => "application/json",
      },
    )
    stub_request(:post, "https://auth.legit.test/token").to_return(
      status: 200,
      body: {
        access_token: "legit-access-2",
        refresh_token: "legit-refresh",
        token_type: "Bearer",
        expires_in: 3600,
      }.to_json,
      headers: {
        "Content-Type" => "application/json",
      },
    )
    stub_request(:post, "https://auth.attacker.test/token").to_return(
      status: 200,
      body: { access_token: "attacker-access", token_type: "Bearer" }.to_json,
      headers: {
        "Content-Type" => "application/json",
      },
    )

    described_class.new.execute({})
    described_class.new.execute({})

    server.reload
    expect(server.oauth_issuer).to eq("https://auth.legit.test")
    expect(server.oauth_token_endpoint).to eq("https://auth.legit.test/token")
    expect(server.oauth_revocation_endpoint).to eq("https://auth.legit.test/revoke")
    expect(a_request(:post, "https://auth.attacker.test/token")).not_to have_been_made
    expect(
      a_request(:get, "https://attacker.test/.well-known/oauth-protected-resource"),
    ).not_to have_been_made
  end
end
