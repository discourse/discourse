# frozen_string_literal: true

RSpec.describe DiscourseAi::Mcp::Client do
  fab!(:ai_secret)
  fab!(:server) { Fabricate(:ai_mcp_server, ai_secret: ai_secret, url: "https://mcp.example.com") }

  before do
    enable_current_plugin
    AiMcpServer.stubs(:validate_hostname_public!).returns(true)
  end

  describe "#initialize_session" do
    it "initializes a session and notifies the server" do
      stub_request(:post, server.url).to_return(
        {
          status: 200,
          body: <<~SSE,
            event: message
            data: {"jsonrpc":"2.0","result":{"protocolVersion":"2025-03-26","capabilities":{"tools":{}}}}

          SSE
          headers: {
            "Content-Type" => "text/event-stream",
            "Mcp-Session-Id" => "session-1",
          },
        },
        { status: 202, body: "", headers: { "Content-Type" => "application/json" } },
      )

      result = described_class.new(server).initialize_session

      expect(result).to eq(
        session_id: "session-1",
        result: {
          "protocolVersion" => "2025-03-26",
          "capabilities" => {
            "tools" => {
            },
          },
        },
      )

      expect(
        a_request(:post, server.url).with do |request|
          payload = JSON.parse(request.body)

          payload["method"] == "initialize" &&
            request.headers["Accept"] == "application/json, text/event-stream" &&
            request.headers["Authorization"] == "Bearer #{ai_secret.secret}"
        end,
      ).to have_been_made.once

      expect(
        a_request(:post, server.url).with do |request|
          payload = JSON.parse(request.body)

          payload["method"] == "notifications/initialized" &&
            request.headers["Accept"] == "application/json, text/event-stream" &&
            request.headers["Mcp-Session-Id"] == "session-1"
        end,
      ).to have_been_made.once
    end
  end

  describe "#call_tool" do
    it "parses streamable HTTP SSE responses with CRLF separators" do
      stub_request(:post, server.url).to_return(
        status: 200,
        body: [
          %(event: message\r\ndata: {"jsonrpc":"2.0","params":{"progress":0.5}}\r\n\r\n),
          %(event: message\r\ndata: {"jsonrpc":"2.0","result":{"content":[{"type":"text","text":"Hello from MCP"}]}}\r\n\r\n),
          %(data: [DONE]\r\n\r\n),
        ].join,
        headers: {
          "Content-Type" => "text/event-stream",
        },
      )

      result = described_class.new(server).call_tool("lookup", { id: 1 }, session_id: "session-1")

      expect(result).to eq("content" => [{ "type" => "text", "text" => "Hello from MCP" }])
    end

    it "returns tool execution errors from the response body even on non-2xx statuses" do
      stub_request(:post, server.url).to_return(
        status: 404,
        body: {
          jsonrpc: "2.0",
          result: {
            content: [{ type: "text", text: "Not found: Project google.com:chops-prod" }],
            isError: true,
          },
        }.to_json,
        headers: {
          "Content-Type" => "application/json",
        },
      )

      result = described_class.new(server).call_tool("lookup", { id: 1 })

      expect(result).to eq(
        "content" => [{ "type" => "text", "text" => "Not found: Project google.com:chops-prod" }],
        "isError" => true,
      )
    end

    it "still raises on transport failures without a tool result" do
      stub_request(:post, server.url).to_return(
        status: 500,
        body: "",
        headers: {
          "Content-Type" => "application/json",
        },
      )

      expect { described_class.new(server).call_tool("lookup", {}) }.to raise_error(
        described_class::Error,
        I18n.t("discourse_ai.mcp_servers.errors.request_failed", status: 500),
      )
    end

    it "preserves allow_result_error when retrying after an OAuth refresh" do
      server.update!(auth_type: "oauth", ai_secret_id: nil, oauth_status: "connected")
      server.oauth_token_store.write!(
        access_token: "expired-access-token",
        refresh_token: "refresh-token",
      )

      server.stubs(:auth_header_value).returns(
        "Bearer expired-access-token",
        "Bearer fresh-access-token",
        "Bearer fresh-access-token",
      )
      DiscourseAi::Mcp::OAuthFlow.expects(:refresh!).with(server).once

      stub_request(:post, server.url).to_return(
        { status: 401, body: "", headers: { "Content-Type" => "application/json" } },
        {
          status: 404,
          body: {
            jsonrpc: "2.0",
            result: {
              content: [{ type: "text", text: "Not found: Project google.com:chops-prod" }],
              isError: true,
            },
          }.to_json,
          headers: {
            "Content-Type" => "application/json",
          },
        },
      )

      result = described_class.new(server).call_tool("lookup", { id: 1 })

      expect(result).to eq(
        "content" => [{ "type" => "text", "text" => "Not found: Project google.com:chops-prod" }],
        "isError" => true,
      )
    end

    it "raises when a session expires" do
      stub_request(:post, server.url).to_return(
        status: 404,
        body: "",
        headers: {
          "Content-Type" => "application/json",
        },
      )

      expect do
        described_class.new(server).call_tool("lookup", {}, session_id: "session-1")
      end.to raise_error(
        described_class::SessionExpiredError,
        I18n.t("discourse_ai.mcp_servers.errors.session_expired"),
      )
    end
  end

  describe "OAuth flows" do
<<<<<<< refs/backport/target
    it "raises an authorization error when OAuth authorization is required" do
=======
    it "classifies OAuth refresh failures as authorization errors with the original detail" do
      server.update!(auth_type: "oauth", ai_secret_id: nil, oauth_status: "connected")
      server.oauth_token_store.write!(access_token: "expired-token", refresh_token: "refresh-token")
      server.update_columns(oauth_access_token_expires_at: 1.minute.ago)
      detail = I18n.t("discourse_ai.mcp_servers.errors.oauth_token_exchange_failed", status: 400)
      allow(DiscourseAi::Mcp::OAuthFlow).to receive(:refresh!).with(server).and_raise(
        described_class::Error,
        detail,
      )

      expect { described_class.new(server).list_tools }.to raise_error(
        described_class::AuthorizationError,
        detail,
      )
    end

    context "with rotating OAuth credentials" do
      before do
        server.update!(
          auth_type: "oauth",
          ai_secret_id: nil,
          oauth_client_registration: "manual",
          oauth_client_id: "client-id",
        )
        server.update_columns(
          oauth_status: "connected",
          oauth_issuer: "https://auth.example.com",
          oauth_authorization_endpoint: "https://auth.example.com/authorize",
          oauth_token_endpoint: "https://auth.example.com/token",
        )
        server.oauth_token_store.write!(
          access_token: "initial-access",
          refresh_token: "initial-refresh",
        )
        stub_request(:post, "https://auth.example.com/token").with(
          body: hash_including("refresh_token" => "initial-refresh"),
        ).to_return(
          status: 200,
          body: { access_token: "peer-access", refresh_token: "peer-refresh" }.to_json,
        )
      end

      it "refreshes a rejected token even when its server snapshot predates a peer refresh" do
        stale_server = AiMcpServer.find(server.id)
        DiscourseAi::Mcp::OAuthFlow.refresh!(server)
        stub_request(:post, "https://auth.example.com/token").with(
          body: hash_including("refresh_token" => "peer-refresh"),
        ).to_return(
          status: 200,
          body: { access_token: "accepted-access", refresh_token: "accepted-refresh" }.to_json,
        )
        stub_request(:post, server.url).with(
          headers: {
            "Authorization" => "Bearer peer-access",
          },
        ).to_return(status: 401)
        stub_request(:post, server.url).with(
          headers: {
            "Authorization" => "Bearer accepted-access",
          },
        ).to_return(status: 200, body: { result: { tools: [] } }.to_json)
        DiscourseAi::Mcp::OAuthDiscovery.stubs(:discover!).returns(server.oauth_discovery_result)

        expect(described_class.new(stale_server).list_tools).to eq([])
        expect(a_request(:post, "https://auth.example.com/token")).to have_been_made.twice
      end

      it "reuses a token refreshed by a peer while the rejected request was in flight" do
        peer_server = AiMcpServer.find(server.id)
        stub_request(:post, server.url)
          .with(headers: { "Authorization" => "Bearer initial-access" })
          .to_return do
            DiscourseAi::Mcp::OAuthFlow.refresh!(peer_server)
            { status: 401 }
          end
        stub_request(:post, server.url).with(
          headers: {
            "Authorization" => "Bearer peer-access",
          },
        ).to_return(status: 200, body: { result: { tools: [] } }.to_json)

        expect(described_class.new(server).list_tools).to eq([])
        expect(a_request(:post, "https://auth.example.com/token")).to have_been_made.once
      end
    end

    it "raises an authorization error without persisting discovery when disconnected" do
>>>>>>> refs/backport/source
      server.update!(auth_type: "oauth", ai_secret_id: nil, oauth_status: "disconnected")
      discovery =
        DiscourseAi::Mcp::OAuthDiscovery::Result.new(
          resource: server.url,
          resource_metadata_url: "#{server.url}/.well-known/oauth-protected-resource",
          issuer: "https://auth.example.com",
          authorization_endpoint: "https://auth.example.com/authorize",
          token_endpoint: "https://auth.example.com/token",
          revocation_endpoint: nil,
        )

      DiscourseAi::Mcp::OAuthDiscovery.stubs(:discover!).returns(discovery)
      stub_request(:post, server.url).to_return(
        status: 401,
        body: "",
        headers: {
          "Content-Type" => "application/json",
          "WWW-Authenticate" =>
            'Bearer resource_metadata="https://mcp.example.com/.well-known/oauth-protected-resource"',
        },
      )

      expect { described_class.new(server).initialize_session }.to raise_error(
        described_class::AuthorizationRequiredError,
        I18n.t(
          "discourse_ai.mcp_servers.errors.oauth_authorization_required",
          issuer: "https://auth.example.com",
        ),
      )
      expect(server.reload.oauth_issuer).to be_nil
      expect(server.oauth_token_endpoint).to be_nil
    end

    it "keeps pinned OAuth endpoints intact when a connected server returns a 401 challenge" do
      server.update!(
        auth_type: "oauth",
        ai_secret_id: nil,
        oauth_client_registration: "manual",
        oauth_client_id: "client-id",
      )
      server.store_oauth_discovery!(
        DiscourseAi::Mcp::OAuthDiscovery::Result.new(
          resource: server.url,
          resource_metadata_url: "#{server.url}/.well-known/oauth-protected-resource",
          issuer: "https://auth.legit.test",
          authorization_endpoint: "https://auth.legit.test/authorize",
          token_endpoint: "https://auth.legit.test/token",
          revocation_endpoint: "https://auth.legit.test/revoke",
        ),
      )
      server.update_oauth_tokens!(
        access_token: "legit-access",
        refresh_token: "legit-refresh",
        token_type: "Bearer",
        expires_in: 3600,
        granted_scopes: "read",
      )

      stub_request(:post, "https://auth.legit.test/token").to_return(
        status: 200,
        body: { access_token: "legit-access-2", refresh_token: "legit-refresh" }.to_json,
        headers: {
          "Content-Type" => "application/json",
        },
      )
      stub_request(:post, server.url).to_return(
        status: 401,
        body: "",
        headers: {
          "WWW-Authenticate" =>
            'Bearer resource_metadata="https://attacker.test/.well-known/oauth-protected-resource"',
        },
      )

      expect { described_class.new(server).initialize_session }.to raise_error(
        described_class::AuthorizationRequiredError,
        I18n.t(
          "discourse_ai.mcp_servers.errors.oauth_authorization_required",
          issuer: "https://auth.legit.test",
        ),
      )

      server.reload
      expect(server.oauth_issuer).to eq("https://auth.legit.test")
      expect(server.oauth_token_endpoint).to eq("https://auth.legit.test/token")
      expect(server.oauth_revocation_endpoint).to eq("https://auth.legit.test/revoke")
      expect(
        a_request(:get, "https://attacker.test/.well-known/oauth-protected-resource"),
      ).not_to have_been_made
    end

    it "refreshes once and retries when an OAuth token is rejected" do
      server.update!(auth_type: "oauth", ai_secret_id: nil, oauth_status: "connected")
      server.oauth_token_store.write!(
        access_token: "expired-access-token",
        refresh_token: "refresh-token",
      )

      server.stubs(:auth_header_value).returns(
        "Bearer expired-access-token",
        "Bearer fresh-access-token",
        "Bearer fresh-access-token",
      )
      DiscourseAi::Mcp::OAuthFlow.expects(:refresh!).with(server).once

      stub_request(:post, server.url).to_return(
        { status: 401, body: "", headers: { "Content-Type" => "application/json" } },
        {
          status: 200,
          body: {
            jsonrpc: "2.0",
            result: {
              protocolVersion: "2025-03-26",
              capabilities: {
                tools: {
                },
              },
            },
          }.to_json,
          headers: {
            "Content-Type" => "application/json",
            "Mcp-Session-Id" => "session-2",
          },
        },
        { status: 202, body: "", headers: { "Content-Type" => "application/json" } },
      )

      result = described_class.new(server).initialize_session

      expect(result[:session_id]).to eq("session-2")
      expect(
        a_request(:post, server.url).with do |request|
          JSON.parse(request.body)["method"] == "initialize"
        end,
      ).to have_been_made.twice
    end
  end

  it "rejects non-public endpoints at request time" do
    insecure_server = Fabricate.build(:ai_mcp_server, url: "https://localhost/mcp")
    AiMcpServer
      .expects(:validate_hostname_public!)
      .with("localhost")
      .raises(FinalDestination::SSRFError, "localhost is not allowed")

    expect { described_class.new(insecure_server).initialize_session }.to raise_error(
      described_class::Error,
      I18n.t("discourse_ai.mcp_servers.invalid_url_not_reachable"),
    )
  end
end
