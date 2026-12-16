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

  it "treats a DNS timeout as an unreachable URL" do
    AiMcpServer.stubs(:validate_hostname_public!).raises(Timeout::Error)

    expect(AiMcpServer.public_https_url?("https://slow-dns.example.com/mcp")).to eq(false)
  end
end
