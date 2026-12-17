# frozen_string_literal: true

RSpec.describe AiMcpServer do
  fab!(:ai_secret)
  fab!(:oauth_client_secret, :ai_secret)

  before { enable_current_plugin }

  it "is valid with a public https url" do
    server = Fabricate.build(:ai_mcp_server, ai_secret: ai_secret)

    expect(server).to be_valid
  end

  it "rejects non-https urls" do
    server = Fabricate.build(:ai_mcp_server, url: "http://example.com")

    expect(server).not_to be_valid
    expect(server.errors[:url]).to include(I18n.t("discourse_ai.mcp_servers.invalid_url_not_https"))
  end

  it "rejects localhost urls" do
    server = Fabricate.build(:ai_mcp_server, url: "https://localhost/mcp")

    expect(server).not_to be_valid
    expect(server.errors[:url]).to include(
      I18n.t("discourse_ai.mcp_servers.invalid_url_not_reachable"),
    )
  end

  it "rejects private ip urls" do
    server = Fabricate.build(:ai_mcp_server, url: "https://127.0.0.1/mcp")

    expect(server).not_to be_valid
    expect(server.errors[:url]).to include(
      I18n.t("discourse_ai.mcp_servers.invalid_url_not_reachable"),
    )
  end

  it "builds a bearer auth header from the configured secret" do
    server = Fabricate(:ai_mcp_server, ai_secret: ai_secret, auth_scheme: "Bearer")

    expect(server.auth_header_value).to eq("Bearer #{ai_secret.secret}")
  end

  it "sends the raw secret when auth scheme is blank" do
    server = Fabricate(:ai_mcp_server, ai_secret: ai_secret, auth_scheme: "")

    expect(server.auth_header_value).to eq(ai_secret.secret)
  end

  it "requires an OAuth client ID for manual OAuth registration" do
    server =
      Fabricate.build(
        :ai_mcp_server,
        auth_type: "oauth",
        oauth_client_registration: "manual",
        oauth_client_secret_ai_secret_id: oauth_client_secret.id,
        oauth_client_id: nil,
      )

    expect(server).not_to be_valid
    expect(server.errors[:oauth_client_id]).to include(
      I18n.t("discourse_ai.mcp_servers.oauth_client_id_required"),
    )
  end

  it "requires advanced OAuth params to be JSON objects" do
    server =
      Fabricate.build(
        :ai_mcp_server,
        auth_type: "oauth",
        oauth_authorization_params: "access_type=offline",
        oauth_token_params: ["audience"],
      )

    expect(server).not_to be_valid
    expect(server.errors[:oauth_authorization_params]).to include(
      I18n.t("discourse_ai.mcp_servers.oauth_authorization_params_invalid"),
    )
    expect(server.errors[:oauth_token_params]).to include(
      I18n.t("discourse_ai.mcp_servers.oauth_token_params_invalid"),
    )
  end

  it "clears advanced OAuth options when auth_type is not oauth" do
    server =
      Fabricate.build(
        :ai_mcp_server,
        auth_type: "header_secret",
        ai_secret: ai_secret,
        oauth_authorization_params: "access_type=offline",
        oauth_token_params: ["audience"],
        oauth_require_refresh_token: true,
      )

    expect(server).to be_valid
    expect(server.oauth_authorization_params).to eq({})
    expect(server.oauth_token_params).to eq({})
    expect(server.oauth_require_refresh_token).to eq(false)
  end

  it "builds an OAuth bearer header from the stored access token" do
    server =
      Fabricate(
        :ai_mcp_server,
        auth_type: "oauth",
        oauth_status: "connected",
        oauth_token_type: "Bearer",
      )
    server.oauth_token_store.write!(access_token: "oauth-access-token", refresh_token: "refresh")

    expect(server.auth_header_value).to eq("Bearer oauth-access-token")
    expect(server.oauth_token.access_token).to eq("oauth-access-token")
    expect(server.oauth_token.refresh_token).to eq("refresh")
  end

  it "capitalizes a lowercase OAuth token type in the Authorization header" do
    server =
      Fabricate(
        :ai_mcp_server,
        auth_type: "oauth",
        oauth_status: "connected",
        oauth_token_type: "bearer",
      )
    server.oauth_token_store.write!(access_token: "oauth-access-token", refresh_token: "refresh")

    expect(server.auth_header_value).to eq("Bearer oauth-access-token")
  end

  it "uses the client metadata URL unless manual registration is selected" do
    server = Fabricate(:ai_mcp_server, auth_type: "oauth")

    expect(server.effective_oauth_client_id).to eq(server.oauth_client_metadata_url)

    server.oauth_client_registration = "manual"
    server.oauth_client_id = "manual-client-id"

    expect(server.effective_oauth_client_id).to eq("manual-client-id")
  end

  it "prefers a dynamically registered client_id over the metadata URL" do
    server = Fabricate(:ai_mcp_server, auth_type: "oauth")
    server.store_dynamic_registration!(client_id: "dynamic-client-id")

    expect(server.reload.effective_oauth_client_id).to eq("dynamic-client-id")
  end

  it "preserves discovered token endpoint auth methods" do
    server = Fabricate(:ai_mcp_server, auth_type: "oauth")
    discovery =
      DiscourseAi::Mcp::OAuthDiscovery::Result.new(
        resource: server.url,
        resource_metadata_url: "#{server.url}/.well-known/oauth-protected-resource",
        issuer: "https://auth.example.com",
        authorization_endpoint: "https://auth.example.com/authorize",
        token_endpoint: "https://auth.example.com/token",
        revocation_endpoint: nil,
        registration_endpoint: nil,
        token_endpoint_auth_methods_supported: %w[client_secret_post],
      )

    server.store_oauth_discovery!(discovery)

    expect(server.reload.oauth_discovery_result.token_endpoint_auth_methods_supported).to eq(
      %w[client_secret_post],
    )
  end

  it "clears dynamically registered client_id and dynamic client_secret when OAuth credentials are cleared" do
    server = Fabricate(:ai_mcp_server, auth_type: "oauth")
    server.store_dynamic_registration!(
      client_id: "dynamic-client-id",
      client_secret: "dynamic-client-secret",
    )
    dynamic_secret_id = server.reload.oauth_client_secret_ai_secret_id

    server.clear_oauth_credentials!

    expect(server.oauth_client_secret_value).to be_nil
    expect(server.reload.oauth_client_id).to be_nil
    expect(server.oauth_client_secret_ai_secret_id).to be_nil
    expect(server.oauth_client_secret_value).to be_nil
    expect(AiSecret.exists?(dynamic_secret_id)).to eq(false)
    expect(server.effective_oauth_client_id).to eq(server.oauth_client_metadata_url)
  end

  it "detaches without destroying a dynamic client_secret that another server still references" do
    first_server = Fabricate(:ai_mcp_server, auth_type: "oauth")
    first_server.store_dynamic_registration!(
      client_id: "dynamic-client-id",
      client_secret: "shared-dynamic-secret",
    )
    shared_secret_id = first_server.reload.oauth_client_secret_ai_secret_id

    second_server =
      Fabricate(
        :ai_mcp_server,
        auth_type: "oauth",
        oauth_client_registration: "manual",
        oauth_client_id: "dynamic-client-id",
        oauth_client_secret_ai_secret_id: shared_secret_id,
      )

    first_server.clear_oauth_credentials!

    expect(first_server.reload.oauth_client_secret_ai_secret_id).to be_nil
    expect(AiSecret.exists?(shared_secret_id)).to eq(true)
    expect(second_server.reload.oauth_client_secret_ai_secret_id).to eq(shared_secret_id)
    expect(second_server.oauth_client_secret_value).to eq("shared-dynamic-secret")

    first_server.destroy!

    expect(AiSecret.exists?(shared_secret_id)).to eq(true)
    expect(second_server.reload.oauth_client_secret_ai_secret_id).to eq(shared_secret_id)
    expect(second_server.oauth_client_secret_value).to eq("shared-dynamic-secret")
  end

  it "preserves manual client_id and client_secret when OAuth credentials are cleared" do
    server =
      Fabricate(
        :ai_mcp_server,
        auth_type: "oauth",
        oauth_client_registration: "manual",
        oauth_client_id: "manual-client-id",
        oauth_client_secret_ai_secret_id: oauth_client_secret.id,
      )
    server.oauth_token_store.write!(access_token: "access", refresh_token: "refresh")

    server.clear_oauth_credentials!

    expect(server.reload.oauth_client_id).to eq("manual-client-id")
    expect(server.oauth_client_secret_ai_secret_id).to eq(oauth_client_secret.id)
    expect(server.oauth_client_secret_value).to eq(oauth_client_secret.secret)
    expect(server.oauth_token_store.refresh_token).to be_nil
  end

  it "clears a previously stored dynamic client_secret when a new registration has no secret" do
    server = Fabricate(:ai_mcp_server, auth_type: "oauth")
    server.store_dynamic_registration!(
      client_id: "dynamic-client-id",
      client_secret: "dynamic-client-secret",
    )
    dynamic_secret_id = server.reload.oauth_client_secret_ai_secret_id

    server.store_dynamic_registration!(client_id: "public-dynamic-client-id")

    expect(server.reload.oauth_client_id).to eq("public-dynamic-client-id")
    expect(server.oauth_client_secret_ai_secret_id).to be_nil
    expect(server.oauth_client_secret_value).to be_nil
    expect(AiSecret.exists?(dynamic_secret_id)).to eq(false)
  end

  it "drops stored credentials and disconnects when store_oauth_discovery! changes the trust target" do
    server = Fabricate(:ai_mcp_server, auth_type: "oauth")
    server.store_oauth_discovery!(
      DiscourseAi::Mcp::OAuthDiscovery::Result.new(
        resource: server.url,
        resource_metadata_url: "#{server.url}/.well-known/oauth-protected-resource",
        issuer: "https://auth.legit.test",
        authorization_endpoint: "https://auth.legit.test/authorize",
        token_endpoint: "https://auth.legit.test/token",
        revocation_endpoint: "https://auth.legit.test/revoke",
        token_endpoint_auth_methods_supported: %w[client_secret_basic],
      ),
    )
    server.store_dynamic_registration!(
      client_id: "legit-client",
      client_secret: "legit-dynamic-secret",
    )
    server.update_oauth_tokens!(
      access_token: "legit-access",
      refresh_token: "legit-refresh",
      token_type: "Bearer",
      expires_in: 3600,
      granted_scopes: "read",
    )

    server.store_oauth_discovery!(
      DiscourseAi::Mcp::OAuthDiscovery::Result.new(
        resource: server.url,
        resource_metadata_url: "#{server.url}/.well-known/oauth-protected-resource",
        issuer: "https://auth.attacker.test",
        authorization_endpoint: "https://auth.attacker.test/authorize",
        token_endpoint: "https://auth.attacker.test/token",
        revocation_endpoint: "https://auth.attacker.test/revoke",
        token_endpoint_auth_methods_supported: %w[client_secret_basic],
      ),
    )

    server.reload
    expect(server.oauth_status).to eq("disconnected")
    expect(server.oauth_token_store.access_token).to be_nil
    expect(server.oauth_token_store.refresh_token).to be_nil
    expect(server.oauth_client_id).to be_nil
    expect(server.oauth_client_secret_value).to be_nil
    expect(server.oauth_token_endpoint).to eq("https://auth.attacker.test/token")
  end

  it "preserves stored credentials when store_oauth_discovery! keeps the same trust target" do
    server = Fabricate(:ai_mcp_server, auth_type: "oauth")
    discovery =
      DiscourseAi::Mcp::OAuthDiscovery::Result.new(
        resource: server.url,
        resource_metadata_url: "#{server.url}/.well-known/oauth-protected-resource",
        issuer: "https://auth.legit.test",
        authorization_endpoint: "https://auth.legit.test/authorize",
        token_endpoint: "https://auth.legit.test/token",
        revocation_endpoint: "https://auth.legit.test/revoke",
        token_endpoint_auth_methods_supported: %w[client_secret_post client_secret_basic],
      )
    server.store_oauth_discovery!(discovery)
    server.update_oauth_tokens!(
      access_token: "legit-access",
      refresh_token: "legit-refresh",
      token_type: "Bearer",
      expires_in: 3600,
      granted_scopes: "read",
    )

    same_target_reordered_methods =
      DiscourseAi::Mcp::OAuthDiscovery::Result.new(
        resource: server.url,
        resource_metadata_url: "#{server.url}/.well-known/oauth-protected-resource",
        issuer: "https://auth.legit.test",
        authorization_endpoint: "https://auth.legit.test/authorize",
        token_endpoint: "https://auth.legit.test/token",
        revocation_endpoint: "https://auth.legit.test/revoke",
        token_endpoint_auth_methods_supported: %w[client_secret_basic client_secret_post],
      )
    server.store_oauth_discovery!(same_target_reordered_methods)

    server.reload
    expect(server.oauth_status).to eq("connected")
    expect(server.oauth_token_store.access_token).to eq("legit-access")
    expect(server.oauth_token_store.refresh_token).to eq("legit-refresh")
  end

  it "preserves dynamically registered client_id across normal saves" do
    server = Fabricate(:ai_mcp_server, auth_type: "oauth")
    server.store_dynamic_registration!(client_id: "dynamic-client-id")

    server.reload
    server.update!(description: "Updated description")

    expect(server.reload.oauth_client_id).to eq("dynamic-client-id")
  end

  it "clears stored OAuth credentials when the OAuth configuration changes" do
    server =
      Fabricate(
        :ai_mcp_server,
        auth_type: "oauth",
        oauth_status: "connected",
        oauth_token_type: "Bearer",
      )
    server.oauth_token_store.write!(access_token: "access-token", refresh_token: "refresh-token")

    server.update!(url: "https://different.example.com/mcp")

    expect(server.reload.oauth_status).to eq("disconnected")
    expect(server.oauth_token).to be_blank
    expect(server.oauth_token_store.access_token).to be_blank
    expect(server.oauth_token_store.refresh_token).to be_blank
  end

  it "clears stored OAuth credentials when advanced OAuth options change" do
    server =
      Fabricate(
        :ai_mcp_server,
        auth_type: "oauth",
        oauth_status: "connected",
        oauth_token_type: "Bearer",
      )
    server.oauth_token_store.write!(access_token: "access-token", refresh_token: "refresh-token")

    server.update!(oauth_authorization_params: { "access_type" => "offline" })

    expect(server.reload.oauth_status).to eq("disconnected")
    expect(server.oauth_token_store.access_token).to be_blank
    expect(server.oauth_token_store.refresh_token).to be_blank
  end

  describe "#record_health_error!" do
    fab!(:server, :ai_mcp_server)

    it "records a new failure" do
      freeze_time

      expect(server.record_health_error!("Connection blocked")).to eq(true)
      server.reload
      expect(server.last_health_status).to eq("error")
      expect(server.last_health_error).to eq("Connection blocked")
      expect(server.last_checked_at).to eq_time(Time.zone.now)
    end

    it "skips the write when the same failure is already recorded" do
      server.record_health_error!("Connection blocked")
      first_checked_at = server.reload.last_checked_at

      freeze_time 1.hour.from_now
      expect(server.record_health_error!("Connection blocked")).to eq(false)
      expect(server.reload.last_checked_at).to eq_time(first_checked_at)
    end

    it "writes the failure once when two loaded instances record it" do
      first = AiMcpServer.find(server.id)
      second = AiMcpServer.find(server.id)

      expect(first.record_health_error!("Connection blocked")).to eq(true)
      expect(second.record_health_error!("Connection blocked")).to eq(false)
      expect(second.last_health_status).to eq("error")
    end

    it "records the failure again after another instance clears it on reconnect" do
      retained = AiMcpServer.find(server.id)
      retained.record_health_error!("Reconnect required")
      AiMcpServer.find(server.id).mark_oauth_authorized!

      expect(retained.record_health_error!("Reconnect required")).to eq(true)
      server.reload
      expect(server.last_health_status).to eq("error")
      expect(server.last_health_error).to eq("Reconnect required")
    end

    it "records a different failure" do
      server.record_health_error!("Connection blocked")

      expect(server.record_health_error!("Reconnect required")).to eq(true)
      expect(server.reload.last_health_error).to eq("Reconnect required")
    end
  end

  it "clears a recorded health failure when OAuth is reconnected" do
    server = Fabricate(:ai_mcp_server)
    server.record_health_error!("Reconnect required")

    server.mark_oauth_authorized!

    server.reload
    expect(server.last_health_status).to eq("unknown")
    expect(server.last_health_error).to be_nil
  end

  it "memoizes serialized tools for count calculations" do
    server = Fabricate(:ai_mcp_server)

    server
      .expects(:tool_definitions)
      .once
      .returns(
        [{ "name" => "search_issues", "description" => "Search issues", "inputSchema" => {} }],
      )
    DiscourseAi::Agents::Tools::Mcp
      .expects(:class_instance)
      .once
      .returns(
        stub(
          signature: {
            description: "Search issues",
            json_schema: {
              type: "object",
              properties: {
                query: {
                  type: "string",
                  description: "Search query",
                },
              },
              required: ["query"],
            },
          },
        ),
      )

    expect(server.tools_for_serialization).to contain_exactly(
      a_hash_including(
        name: "search_issues",
        parameters: [
          a_hash_including(
            name: "query",
            type: "string",
            description: "Search query",
            required: true,
          ),
        ],
      ),
    )
    expect(server.tool_count).to eq(1)
    expect(server.token_count).to be > 0
  end
end
