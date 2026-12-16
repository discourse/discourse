# frozen_string_literal: true

describe DiscourseMcp::OAuth do
  fab!(:user)
  fab!(:group)
  fab!(:other_group, :group)

  let(:granted_scopes) { %w[mcp:profile:read mcp:content:read] }

  let(:client) do
    McpOauthClient.create!(
      client_id: "oauth-spec-client",
      name: "OAuth spec client",
      registration_type: "pre_registered",
      trust_state: "approved",
      redirect_uris: ["http://127.0.0.1/callback"],
    )
  end
  let(:authorization) do
    described_class::AuthorizationGrant.create!(
      user: user,
      client: client,
      redirect_uri: client.redirect_uris.first,
      requested_scopes: granted_scopes,
    )
  end
  let(:verifier) { "v" * 43 }
  let(:challenge) { Base64.urlsafe_encode64(Digest::SHA256.digest(verifier), padding: false) }

  before do
    SiteSetting.mcp_server_enabled = true
    group.add(user)
    other_group.add(user)
    McpGroupScope.create!(group: group, scope: "mcp:profile:read")
    McpGroupScope.create!(group: other_group, scope: "mcp:content:read")
  end

  describe "registration management" do
    let(:client_id) { "https://client.example.com/oauth/client.json" }
    let!(:metadata_client) do
      McpOauthClient.create!(
        client_id: client_id,
        name: "Original name",
        registration_type: "cimd",
        trust_state: "approved",
        redirect_uris: ["https://client.example.com/manual"],
      )
    end
    let(:published_uris) { ["https://client.example.com/published"] }

    before do
      SiteSetting.mcp_oauth_client_id_metadata_policy = "any_domain"
      response = instance_double(Net::HTTPOK, code: "200")
      allow(response).to receive(:[]).with("Content-Type").and_return("application/json")
      destination = instance_double(FinalDestination)
      allow(FinalDestination).to receive(:new).and_return(destination)
      allow(destination).to receive(:get).and_yield(
        response,
        {
          client_id: client_id,
          client_name: "Published name",
          redirect_uris: published_uris,
        }.to_json,
        URI(client_id),
      ).and_return(client_id)
    end

    it "keeps updating published registration details after an unchanged save" do
      metadata_client.update_registration!(
        name: metadata_client.name,
        redirect_uris: metadata_client.redirect_uris,
      )
      described_class::ClientResolver.resolve!(client_id, force: true, user: user)
      expect(metadata_client.reload).to have_attributes(
        name: "Published name",
        redirect_uris: published_uris,
      )
    end

    it "preserves both registration details after an admin edits the name" do
      metadata_client.update_registration!(name: "Admin chosen name")

      described_class::ClientResolver.resolve!(client_id, force: true, user: user)

      expect(metadata_client.reload).to have_attributes(
        name: "Admin chosen name",
        redirect_uris: ["https://client.example.com/manual"],
      )
    end

    it "preserves both registration details after an admin edits the redirects" do
      metadata_client.update_registration!(
        name: metadata_client.name,
        redirect_uris: ["https://client.example.com/admin"],
      )

      described_class::ClientResolver.resolve!(client_id, force: true, user: user)

      expect(metadata_client.reload).to have_attributes(
        name: "Original name",
        redirect_uris: ["https://client.example.com/admin"],
      )
    end
  end

  describe "dynamically registered clients" do
    let(:registered_client) do
      registration =
        described_class::ClientRegistration.register!(
          "client_name" => "Registered agent",
          "redirect_uris" => ["https://agent.example.com/callback"],
        )
      McpOauthClient.find_by!(client_id: registration[:client_id])
    end

    def grant(client)
      described_class::AuthorizationGrant.create!(
        user:,
        client:,
        redirect_uri: client.redirect_uris.first,
        requested_scopes: granted_scopes,
      )
    end

    it "resolves them only while registration is allowed" do
      expect(described_class::ClientResolver.resolve!(registered_client.client_id, user:)).to eq(
        registered_client,
      )

      SiteSetting.mcp_oauth_dynamic_client_registration = false

      expect {
        described_class::ClientResolver.resolve!(registered_client.client_id, user:)
      }.to raise_error(Discourse::InvalidAccess)
    end

    def expect_consent_required_only_for_registered_client
      registered_grant = grant(registered_client)
      other_grant = grant(client)
      access_token = McpOauthAccessToken.issue!(authorization: registered_grant)
      refresh_token, refresh_record = McpOauthRefreshToken.issue!(authorization: registered_grant)
      request = Struct.new(:authorization).new("Bearer #{access_token}")

      yield

      expect(registered_grant.reload.status).to eq("consent_required")
      expect(other_grant.reload.status).to eq("active")
      expect(
        DiscourseMcp::AuthorizationStatus.for([registered_grant]).fetch(registered_grant.id),
      ).to eq("consent_required")
      expect(
        McpOauthAccessToken.find_by(
          token_hash: McpOauthAccessToken.digest(access_token),
        ).revoked_at,
      ).to be_present
      expect(refresh_record.reload.revoked_at).to be_present
      expect { DiscourseMcp::Authenticator.new(request).authenticate! }.to raise_error(
        DiscourseMcp::AuthenticationError,
      )
      expect do
        described_class::TokenIssuer.refresh!(
          refresh_token:,
          client_id: registered_client.client_id,
          resource: DiscourseMcp.resource_url,
        )
      end.to raise_error(Discourse::InvalidAccess)
    end

    it "asks for consent again once registration is turned off" do
      expect_consent_required_only_for_registered_client do
        SiteSetting.mcp_oauth_dynamic_client_registration = false
      end
    end

    it "asks for consent again once only approved domains may identify a client" do
      expect_consent_required_only_for_registered_client do
        SiteSetting.mcp_oauth_client_id_metadata_policy = "approved_domains"
      end
    end

    it "leaves other apps' grants alone when no app has registered" do
      other_grant = grant(client)

      SiteSetting.mcp_oauth_dynamic_client_registration = false

      expect(other_grant.reload.status).to eq("active")
    end
  end

  it "rejects an unapproved metadata domain before registering the client" do
    client_id = "https://unapproved.example.com/oauth/client.json"
    SiteSetting.mcp_oauth_client_id_metadata_policy = "approved_domains"
    SiteSetting.mcp_oauth_client_id_metadata_domains = "approved.example.com"
    allow(described_class::ClientResolver).to receive(:fetch_metadata).and_return(
      {
        "client_id" => client_id,
        "client_name" => "Unapproved client",
        "redirect_uris" => ["https://unapproved.example.com/callback"],
      },
    )

    expect { described_class::ClientResolver.resolve!(client_id, user:) }.to raise_error(
      Discourse::InvalidAccess,
    )
    expect(McpOauthClient.find_by(client_id:)).to eq(nil)
  end

  it "rejects a cached metadata client that the current trust policy does not allow" do
    SiteSetting.mcp_oauth_client_id_metadata_policy = "disabled"
    client_id = "https://client.example.com/oauth/client.json"
    McpOauthClient.create!(
      client_id:,
      name: "Cached metadata client",
      registration_type: "cimd",
      trust_state: "approved",
      metadata_uri: client_id,
      metadata_expires_at: 1.hour.from_now,
      redirect_uris: ["https://client.example.com/callback"],
    )

    expect { described_class::ClientResolver.resolve!(client_id, user:) }.to raise_error(
      Discourse::InvalidAccess,
    )
  end

  it "rejects client ID URLs containing dot path segments" do
    SiteSetting.mcp_oauth_client_id_metadata_policy = "any_domain"
    client_id = "https://client.example.com/oauth/../client.json"
    allow(described_class::ClientResolver).to receive(:fetch_metadata).and_return(
      {
        "client_id" => client_id,
        "client_name" => "Invalid metadata client",
        "redirect_uris" => ["https://client.example.com/callback"],
      },
    )

    expect { described_class::ClientResolver.resolve!(client_id, user:) }.to raise_error(
      Discourse::InvalidAccess,
    )
    expect(McpOauthClient.find_by(client_id:)).to eq(nil)
  end

  it "accepts metadata when none is one of the supported client authentication methods" do
    SiteSetting.mcp_oauth_client_id_metadata_policy = "any_domain"
    client_id = "https://client.example.com/oauth/client.json"
    allow(described_class::ClientResolver).to receive(:fetch_metadata).and_return(
      {
        "client_id" => client_id,
        "client_name" => "Metadata client",
        "redirect_uris" => ["https://client.example.com/callback"],
        "token_endpoint_auth_method" => "private_key_jwt",
        "token_endpoint_auth_methods_supported" => %w[none private_key_jwt],
      },
    )

    resolved_client = described_class::ClientResolver.resolve!(client_id, user:)

    expect(resolved_client).to have_attributes(
      client_id: client_id,
      registration_type: "cimd",
      trust_state: "approved",
    )
  end

  it "rejects metadata that requires unsupported client authentication" do
    SiteSetting.mcp_oauth_client_id_metadata_policy = "any_domain"
    client_id = "https://client.example.com/oauth/client.json"
    allow(described_class::ClientResolver).to receive(:fetch_metadata).and_return(
      {
        "client_id" => client_id,
        "client_name" => "Confidential metadata client",
        "redirect_uris" => ["https://client.example.com/callback"],
        "token_endpoint_auth_method" => "private_key_jwt",
      },
    )

    expect { described_class::ClientResolver.resolve!(client_id, user:) }.to raise_error(
      Discourse::InvalidAccess,
    )
    expect(McpOauthClient.find_by(client_id:)).to eq(nil)
  end

  it "rejects metadata when the preferred authentication method is not a supported choice" do
    SiteSetting.mcp_oauth_client_id_metadata_policy = "any_domain"
    client_id = "https://client.example.com/oauth/client.json"
    allow(described_class::ClientResolver).to receive(:fetch_metadata).and_return(
      {
        "client_id" => client_id,
        "client_name" => "Inconsistent metadata client",
        "redirect_uris" => ["https://client.example.com/callback"],
        "token_endpoint_auth_method" => "private_key_jwt",
        "token_endpoint_auth_methods_supported" => ["none"],
      },
    )

    expect { described_class::ClientResolver.resolve!(client_id, user:) }.to raise_error(
      Discourse::InvalidAccess,
    )
    expect(McpOauthClient.find_by(client_id:)).to eq(nil)
  end

  it "handles metadata responses without a body chunk" do
    SiteSetting.mcp_oauth_client_id_metadata_policy = "any_domain"
    client_id = "https://client.example.com/oauth/client.json"
    response = instance_double(Net::HTTPResponse, code: "302")
    allow(response).to receive(:[]).with("Content-Type").and_return("text/html")
    destination = instance_double(FinalDestination)
    allow(FinalDestination).to receive(:new).and_return(destination)
    allow(destination).to receive(:get).and_yield(response, nil, nil)

    expect { described_class::ClientResolver.resolve!(client_id, user:) }.to raise_error(
      Discourse::InvalidAccess,
    )
  end

  it "rejects metadata whose response stopped before the end" do
    SiteSetting.mcp_oauth_client_id_metadata_policy = "any_domain"
    client_id = "https://client.example.com/oauth/client.json"
    response = instance_double(Net::HTTPResponse, code: "200")
    allow(response).to receive(:[]).with("Content-Type").and_return("application/json")
    destination = instance_double(FinalDestination)
    allow(FinalDestination).to receive(:new).and_return(destination)
    allow(destination).to receive(:get).and_yield(
      response,
      {
        client_id:,
        client_name: "Client",
        redirect_uris: ["https://client.example.com/callback"],
      }.to_json,
      nil,
    ).and_return(nil)

    expect { described_class::ClientResolver.resolve!(client_id, user:) }.to raise_error(
      Discourse::InvalidAccess,
    )
  end

  it "rejects metadata that cannot be fetched" do
    SiteSetting.mcp_oauth_client_id_metadata_policy = "any_domain"
    client_id = "https://client.example.com/oauth/client.json"
    destination = instance_double(FinalDestination)
    allow(FinalDestination).to receive(:new).and_return(destination)
    allow(destination).to receive(:get).and_raise(Errno::ECONNREFUSED)

    expect { described_class::ClientResolver.resolve!(client_id, user:) }.to raise_error(
      Discourse::InvalidAccess,
    )
  end

  it "rate limits metadata lookups across hostname case variants" do
    SiteSetting.mcp_oauth_client_id_metadata_policy = "any_domain"
    RateLimiter.enable
    users = 4.times.map { Fabricate(:user) }
    lowercase_host = "client-#{SecureRandom.hex}.example.com"
    uppercase_host = lowercase_host.upcase
    allow(described_class::ClientResolver).to receive(:fetch_metadata) do |uri|
      {
        "client_id" => uri.to_s,
        "client_name" => "Metadata client",
        "redirect_uris" => ["https://client.example.com/callback"],
      }
    end

    30.times do |index|
      host = index.even? ? lowercase_host : uppercase_host
      described_class::ClientResolver.resolve!(
        "https://#{host}/oauth/client-#{index}.json",
        user: users[index % users.length],
      )
    end

    expect do
      described_class::ClientResolver.resolve!(
        "https://#{uppercase_host}/oauth/client-30.json",
        user: users.last,
      )
    end.to raise_error(RateLimiter::LimitExceeded)
  end

  it "rejects existing credentials when the current policy no longer allows the client" do
    SiteSetting.mcp_oauth_client_id_metadata_policy = "any_domain"
    client_id = "https://client.example.com/oauth/client.json"
    metadata_client =
      McpOauthClient.create!(
        client_id:,
        name: "Metadata client",
        registration_type: "cimd",
        trust_state: "approved",
        metadata_uri: client_id,
        redirect_uris: ["https://client.example.com/callback"],
      )
    metadata_authorization =
      described_class::AuthorizationGrant.create!(
        user:,
        client: metadata_client,
        redirect_uri: metadata_client.redirect_uris.first,
        requested_scopes: granted_scopes,
      )
    access_token = McpOauthAccessToken.issue!(authorization: metadata_authorization)
    refresh_token, = McpOauthRefreshToken.issue!(authorization: metadata_authorization)
    request = Struct.new(:authorization).new("Bearer #{access_token}")
    SiteSetting.stubs(:mcp_oauth_client_id_metadata_policy).returns("disabled")

    expect { DiscourseMcp::Authenticator.new(request).authenticate! }.to raise_error(
      DiscourseMcp::AuthenticationError,
    )
    expect do
      described_class::TokenIssuer.refresh!(
        refresh_token:,
        client_id:,
        resource: DiscourseMcp.resource_url,
      )
    end.to raise_error(Discourse::InvalidAccess)
  end

  it "revokes metadata client grants when an approved domain is removed" do
    SiteSetting.mcp_oauth_client_id_metadata_policy = "approved_domains"
    SiteSetting.mcp_oauth_client_id_metadata_domains = "client.example.com"
    client_id = "https://client.example.com/oauth/client.json"
    metadata_client =
      McpOauthClient.create!(
        client_id:,
        name: "Metadata client",
        registration_type: "cimd",
        trust_state: "approved",
        metadata_uri: client_id,
        redirect_uris: ["https://client.example.com/callback"],
      )
    metadata_authorization =
      described_class::AuthorizationGrant.create!(
        user:,
        client: metadata_client,
        redirect_uri: metadata_client.redirect_uris.first,
        requested_scopes: granted_scopes,
      )
    access_token = McpOauthAccessToken.issue!(authorization: metadata_authorization)
    refresh_token, refresh_record =
      McpOauthRefreshToken.issue!(authorization: metadata_authorization)

    SiteSetting.mcp_oauth_client_id_metadata_domains = "other.example.com"

    expect(metadata_client.reload.trust_state).to eq("pending")
    expect(metadata_authorization.reload.status).to eq("consent_required")
    expect(
      McpOauthAccessToken.find_by(token_hash: McpOauthAccessToken.digest(access_token)).revoked_at,
    ).to be_present
    expect(refresh_record.reload.revoked_at).to be_present
    expect do
      described_class::TokenIssuer.refresh!(
        refresh_token:,
        client_id:,
        resource: DiscourseMcp.resource_url,
      )
    end.to raise_error(Discourse::InvalidAccess)
  end

  it "authorizes scopes combined from all of the user's groups" do
    expect(authorization.scopes).to contain_exactly(*granted_scopes)
  end

  it "rejects a new grant for an anonymous shadow" do
    AnonymousUser.create!(user: user, master_user: Fabricate(:user), active: true)

    expect { authorization }.to raise_error(Discourse::InvalidAccess)
  end

  it "rejects credentials from a legacy grant for a historical anonymous shadow" do
    code =
      McpOauthAuthorizationCode.issue!(
        authorization:,
        redirect_uri: client.redirect_uris.first,
        resource: DiscourseMcp.resource_url,
        code_challenge: challenge,
      )
    access_token = McpOauthAccessToken.issue!(authorization:)
    refresh_token, = McpOauthRefreshToken.issue!(authorization:)
    request = Struct.new(:authorization).new("Bearer #{access_token}")
    AnonymousUser.create!(user: user, master_user: Fabricate(:user), active: false)

    expect do
      described_class::TokenIssuer.exchange_code!(
        code:,
        client_id: client.client_id,
        redirect_uri: client.redirect_uris.first,
        code_verifier: verifier,
        resource: DiscourseMcp.resource_url,
      )
    end.to raise_error(Discourse::InvalidAccess)
    expect do
      described_class::TokenIssuer.refresh!(
        refresh_token:,
        client_id: client.client_id,
        resource: DiscourseMcp.resource_url,
      )
    end.to raise_error(Discourse::InvalidAccess)
    expect { DiscourseMcp::Authenticator.new(request).authenticate! }.to raise_error(
      DiscourseMcp::AuthenticationError,
    )
  end

  it "rejects even an unscoped legacy bearer token for an anonymous shadow" do
    access_token = McpOauthAccessToken.issue!(authorization:, scopes: [])
    request = Struct.new(:authorization).new("Bearer #{access_token}")
    AnonymousUser.create!(user: user, master_user: Fabricate(:user), active: false)

    expect { DiscourseMcp::Authenticator.new(request).authenticate! }.to raise_error(
      DiscourseMcp::AuthenticationError,
    )
  end

  it "requires the initial scope when granting authorization" do
    expect do
      described_class::AuthorizationGrant.create!(
        user: user,
        client: client,
        redirect_uri: client.redirect_uris.first,
        requested_scopes: %w[mcp:content:read],
      )
    end.to raise_error(Discourse::InvalidAccess)
  end

  it "grants only requested scopes that the user is eligible for" do
    authorization =
      described_class::AuthorizationGrant.create!(
        user: user,
        client: client,
        redirect_uri: client.redirect_uris.first,
        requested_scopes: %w[mcp:profile:read mcp:content:write],
      )

    expect(authorization.scopes).to eq(["mcp:profile:read"])
  end

  it "does not add newly eligible scopes during refresh" do
    subset_authorization =
      described_class::AuthorizationGrant.create!(
        user: user,
        client: client,
        redirect_uri: client.redirect_uris.first,
        requested_scopes: %w[mcp:profile:read],
      )
    refresh_token, = McpOauthRefreshToken.issue!(authorization: subset_authorization)
    McpGroupScope.create!(group: group, scope: "mcp:content:write")

    result =
      described_class::TokenIssuer.refresh!(
        refresh_token: refresh_token,
        client_id: client.client_id,
        resource: DiscourseMcp.resource_url,
      )

    expect(result[:scope]).to eq("mcp:profile:read")
  end

  it "does not allow refresh to remove the initial scope" do
    refresh_token, = McpOauthRefreshToken.issue!(authorization: authorization)

    expect do
      described_class::TokenIssuer.refresh!(
        refresh_token: refresh_token,
        client_id: client.client_id,
        resource: DiscourseMcp.resource_url,
        requested_scopes: %w[mcp:content:read],
      )
    end.to raise_error(Discourse::InvalidAccess)
  end

  it "keeps a token valid while another group still provides every token scope" do
    McpGroupScope.create!(group: group, scope: "mcp:content:read")
    access_token = McpOauthAccessToken.issue!(authorization: authorization)
    request = Struct.new(:authorization).new("Bearer #{access_token}")

    McpGroupScope.where(group: other_group, scope: "mcp:content:read").delete_all

    expect(DiscourseMcp::Authenticator.new(request).authenticate!).to be_a(
      DiscourseMcp::RequestContext,
    )

    McpGroupScope.where(group: group, scope: "mcp:content:read").delete_all

    expect { DiscourseMcp::Authenticator.new(request).authenticate! }.to raise_error(
      DiscourseMcp::AuthenticationError,
    )
  end

  it "keeps a subset token valid when another authorized scope is no longer eligible" do
    access_token =
      McpOauthAccessToken.issue!(authorization: authorization, scopes: %w[mcp:profile:read])
    request = Struct.new(:authorization).new("Bearer #{access_token}")

    McpGroupScope.where(group: other_group, scope: "mcp:content:read").delete_all

    expect(DiscourseMcp::AuthorizationStatus.for([authorization])[authorization.id]).to eq(
      "access_removed",
    )
    expect(DiscourseMcp::Authenticator.new(request).authenticate!).to be_a(
      DiscourseMcp::RequestContext,
    )
  end

  it "exchanges an S256 authorization code exactly once" do
    code =
      McpOauthAuthorizationCode.issue!(
        authorization: authorization,
        redirect_uri: client.redirect_uris.first,
        resource: DiscourseMcp.resource_url,
        code_challenge: challenge,
      )

    result =
      described_class::TokenIssuer.exchange_code!(
        code: code,
        client_id: client.client_id,
        redirect_uri: client.redirect_uris.first,
        code_verifier: verifier,
        resource: DiscourseMcp.resource_url,
      )

    expect(result.slice(:token_type, :scope)).to eq(
      token_type: "Bearer",
      scope: granted_scopes.join(" "),
    )
    expect(result.values_at(:access_token, :refresh_token)).to all(be_present)
    expect do
      described_class::TokenIssuer.exchange_code!(
        code: code,
        client_id: client.client_id,
        redirect_uri: client.redirect_uris.first,
        code_verifier: verifier,
        resource: DiscourseMcp.resource_url,
      )
    end.to raise_error(Discourse::InvalidAccess)
  end

  it "rotates refresh tokens and revokes the family when a consumed token is replayed" do
    refresh_token, record = McpOauthRefreshToken.issue!(authorization: authorization)

    result =
      described_class::TokenIssuer.refresh!(
        refresh_token: refresh_token,
        client_id: client.client_id,
        resource: DiscourseMcp.resource_url,
      )

    expect(result[:refresh_token]).to be_present
    expect(record.reload.consumed_at).to be_present
    expect do
      described_class::TokenIssuer.refresh!(
        refresh_token: refresh_token,
        client_id: client.client_id,
        resource: DiscourseMcp.resource_url,
      )
    end.to raise_error(Discourse::InvalidAccess)
    expect(
      McpOauthRefreshToken.where(family_id: record.family_id).where(revoked_at: nil),
    ).to be_empty
  end

  it "invalidates existing credentials when consent is replaced" do
    access_token = McpOauthAccessToken.issue!(authorization: authorization)

    described_class::AuthorizationGrant.create!(
      user: user,
      client: client,
      redirect_uri: client.redirect_uris.first,
      requested_scopes: %w[mcp:profile:read],
    )

    request = Struct.new(:authorization).new("Bearer #{access_token}")
    expect { DiscourseMcp::Authenticator.new(request).authenticate! }.to raise_error(
      DiscourseMcp::AuthenticationError,
    )
    expect(
      McpOauthAccessToken.find_by(token_hash: McpOauthAccessToken.digest(access_token)).revoked_at,
    ).to be_present
  end

  it "rejects credentials consented before the latest primitive consent change" do
    access_token = McpOauthAccessToken.issue!(authorization: authorization)
    McpPrimitive.create!(
      kind: "tool",
      identifier: "discourse_read_post",
      enabled: true,
      consent_required_at: 1.second.from_now,
    )
    request = Struct.new(:authorization).new("Bearer #{access_token}")

    expect { DiscourseMcp::Authenticator.new(request).authenticate! }.to raise_error(
      DiscourseMcp::AuthenticationError,
    )
  end

  it "rejects refresh scopes removed from the user's current group access" do
    refresh_token, = McpOauthRefreshToken.issue!(authorization: authorization)
    McpGroupScope.where(group: other_group, scope: "mcp:content:read").delete_all

    expect do
      described_class::TokenIssuer.refresh!(
        refresh_token: refresh_token,
        client_id: client.client_id,
        resource: DiscourseMcp.resource_url,
      )
    end.to raise_error(Discourse::InvalidAccess)
  end

  it "rejects authorization while the MCP server is disabled" do
    SiteSetting.mcp_server_enabled = false

    expect do
      described_class::AuthorizationGrant.create!(
        user: user,
        client: client,
        redirect_uri: client.redirect_uris.first,
        requested_scopes: granted_scopes,
      )
    end.to raise_error(Discourse::InvalidAccess)
  end
end
