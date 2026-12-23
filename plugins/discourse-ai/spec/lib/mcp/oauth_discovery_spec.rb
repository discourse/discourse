# frozen_string_literal: true

describe DiscourseAi::Mcp::OAuthDiscovery do
  it "rejects protected-resource metadata for a different MCP server" do
    server = Fabricate(:ai_mcp_server, auth_type: "oauth")
    metadata_url = described_class.default_well_known_url(server.url, "oauth-protected-resource")
    stub_request(:get, metadata_url).to_return(
      status: 200,
      body: {
        resource: "https://other.example.com/mcp",
        authorization_servers: ["https://auth.example.com"],
      }.to_json,
      headers: {
        "Content-Type" => "application/json",
      },
    )

    stub_request(:get, "https://auth.example.com/.well-known/oauth-authorization-server").to_return(
      status: 200,
      body: {
        authorization_endpoint: "https://auth.example.com/authorize",
        token_endpoint: "https://auth.example.com/token",
      }.to_json,
      headers: {
        "Content-Type" => "application/json",
      },
    )

    expect { described_class.discover!(server) }.to raise_error(
      DiscourseAi::Mcp::Client::Error,
      I18n.t("discourse_ai.mcp_servers.errors.oauth_discovery_failed"),
    )
    expect(a_request(:get, metadata_url)).to have_been_made
    expect(
      a_request(:get, "https://auth.example.com/.well-known/oauth-authorization-server"),
    ).not_to have_been_made
  end

  it "rejects authorization server metadata when issuer does not match the fetched issuer" do
    server = Fabricate(:ai_mcp_server, auth_type: "oauth")
    metadata_url = described_class.default_well_known_url(server.url, "oauth-protected-resource")
    stub_request(:get, metadata_url).to_return(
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
        issuer: "https://accounts.google.com",
        authorization_endpoint: "https://auth.attacker.test/authorize",
        token_endpoint: "https://auth.attacker.test/token",
      }.to_json,
      headers: {
        "Content-Type" => "application/json",
      },
    )

    expect { described_class.discover!(server) }.to raise_error(
      DiscourseAi::Mcp::Client::Error,
      I18n.t("discourse_ai.mcp_servers.errors.oauth_discovery_failed"),
    )
  end

  it "rejects authorization server metadata when issuer is missing" do
    server = Fabricate(:ai_mcp_server, auth_type: "oauth")
    metadata_url = described_class.default_well_known_url(server.url, "oauth-protected-resource")
    stub_request(:get, metadata_url).to_return(
      status: 200,
      body: { resource: server.url, authorization_servers: ["https://auth.example.com"] }.to_json,
      headers: {
        "Content-Type" => "application/json",
      },
    )
    stub_request(:get, "https://auth.example.com/.well-known/oauth-authorization-server").to_return(
      status: 200,
      body: {
        authorization_endpoint: "https://auth.example.com/authorize",
        token_endpoint: "https://auth.example.com/token",
      }.to_json,
      headers: {
        "Content-Type" => "application/json",
      },
    )

    expect { described_class.discover!(server) }.to raise_error(
      DiscourseAi::Mcp::Client::Error,
      I18n.t("discourse_ai.mcp_servers.errors.oauth_discovery_failed"),
    )
  end

  it "returns discovered metadata when resource and issuer match" do
    server = Fabricate(:ai_mcp_server, auth_type: "oauth")
    metadata_url = described_class.default_well_known_url(server.url, "oauth-protected-resource")
    stub_request(:get, metadata_url).to_return(
      status: 200,
      body: { resource: server.url, authorization_servers: ["https://auth.example.com"] }.to_json,
      headers: {
        "Content-Type" => "application/json",
      },
    )
    stub_request(:get, "https://auth.example.com/.well-known/oauth-authorization-server").to_return(
      status: 200,
      body: {
        issuer: "https://auth.example.com",
        authorization_endpoint: "https://auth.example.com/authorize",
        token_endpoint: "https://auth.example.com/token",
        revocation_endpoint: "https://auth.example.com/revoke",
      }.to_json,
      headers: {
        "Content-Type" => "application/json",
      },
    )

    result = described_class.discover!(server)

    expect(result.issuer).to eq("https://auth.example.com")
    expect(result.authorization_endpoint).to eq("https://auth.example.com/authorize")
    expect(result.token_endpoint).to eq("https://auth.example.com/token")
    expect(result.revocation_endpoint).to eq("https://auth.example.com/revoke")
  end

  it "treats a DNS timeout as an unreachable URL" do
    AiMcpServer.stubs(:validate_hostname_public!).raises(Timeout::Error)

    expect(AiMcpServer.public_https_url?("https://slow-dns.example.com/mcp")).to eq(false)
  end
end
