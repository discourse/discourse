# frozen_string_literal: true

describe McpOauthAuthorizationsController do
  fab!(:admin)
  fab!(:user)

  before { SiteSetting.mcp_server_enabled = true }

  describe "#show" do
    it "redirects anonymous users to login and preserves the authorization request" do
      SiteSetting.login_required = true
      client =
        McpOauthClient.create!(
          client_id: "login-client",
          name: "Login client",
          registration_type: "pre_registered",
          trust_state: "approved",
          redirect_uris: ["http://127.0.0.1/callback"],
        )
      authorization_url =
        "/oauth2/mcp/authorize?" +
          {
            client_id: client.client_id,
            redirect_uri: client.redirect_uris.first,
            response_type: "code",
            code_challenge: "a" * 43,
            code_challenge_method: "S256",
            resource: DiscourseMcp.resource_url,
            scope: "mcp:profile:read mcp:content:read",
            state: "client-state",
          }.to_query

      get authorization_url

      expect(response).to redirect_to("/login")
      destination_url = cookies[:destination_url]
      expect(destination_url).to eq("http://test.localhost#{authorization_url}")

      sign_in(admin)
      get URI(destination_url).request_uri

      expect(response.status).to eq(200)
      expect(response.body).to include(client.name)
    end
  end

  describe "#create" do
    it "rejects anonymous consent submissions" do
      SiteSetting.login_required = true

      post "/oauth2/mcp/authorize", params: { decision: "approve" }

      expect(response.status).to eq(403)
      expect(McpOauthAuthorization.count).to eq(0)
    end

    it "does not grant access once a password change revokes the session mid-request" do
      sign_in(admin)
      client =
        McpOauthClient.create!(
          client_id: "password-change-client",
          name: "Password change client",
          registration_type: "pre_registered",
          trust_state: "approved",
          redirect_uris: ["http://127.0.0.1/callback"],
        )
      allow(DiscourseMcp::OAuth::ClientResolver).to receive(
        :resolve!,
      ).and_wrap_original do |original, *args, **kwargs|
        result = original.call(*args, **kwargs)
        admin.reload.update!(password: "a-new-secure-password")
        result
      end

      post "/oauth2/mcp/authorize",
           params: {
             client_id: client.client_id,
             redirect_uri: client.redirect_uris.first,
             response_type: "code",
             code_challenge: "a" * 43,
             code_challenge_method: "S256",
             resource: DiscourseMcp.resource_url,
             scope: "mcp:profile:read",
             decision: "approve",
           }

      expect(response.status).to eq(403)
      expect(McpOauthAuthorization.where(user: admin)).to be_empty
    end
  end

  it "labels the OAuth resource as the MCP server" do
    sign_in(admin)
    client =
      McpOauthClient.create!(
        client_id: "consent-page-client",
        name: "Consent page client",
        registration_type: "pre_registered",
        trust_state: "approved",
        redirect_uris: ["http://127.0.0.1/callback"],
      )

    get "/oauth2/mcp/authorize",
        params: {
          client_id: client.client_id,
          redirect_uri: client.redirect_uris.first,
          response_type: "code",
          code_challenge: "a" * 43,
          code_challenge_method: "S256",
          resource: DiscourseMcp.resource_url,
          scope: "mcp:profile:read mcp:content:read",
        }

    expect(response.status).to eq(200)
    labels = Nokogiri.HTML5(response.body).css("dt").map(&:text)
    expect(labels).to include(I18n.t("mcp.oauth.resource"))
    expect(Nokogiri.HTML5(response.body).text).to include(I18n.t("mcp.oauth.acts_as_you"))
  end

  it "warns that a dynamically registered app's name isn't verified" do
    sign_in(admin)
    registration =
      DiscourseMcp::OAuth::ClientRegistration.register!(
        "client_name" => "Totally Claude",
        "redirect_uris" => ["https://agent.example.com/callback"],
      )

    get "/oauth2/mcp/authorize",
        params: {
          client_id: registration[:client_id],
          redirect_uri: "https://agent.example.com/callback",
          response_type: "code",
          code_challenge: "a" * 43,
          code_challenge_method: "S256",
          resource: DiscourseMcp.resource_url,
          scope: "mcp:profile:read",
        }

    expect(response.status).to eq(200)
    expect(Nokogiri.HTML5(response.body).at_css(".mcp-consent__unverified").text).to eq(
      I18n.t("mcp.oauth.unverified_client", client_name: "Totally Claude"),
    )
  end

  it "prevents the authorization page from being framed when site embedding is enabled" do
    sign_in(admin)
    SiteSetting.allow_embedding_site_in_an_iframe = true
    SiteSetting.content_security_policy = false
    client =
      McpOauthClient.create!(
        client_id: "framing-protection-client",
        name: "Framing protection client",
        registration_type: "pre_registered",
        trust_state: "approved",
        redirect_uris: ["http://127.0.0.1/callback"],
      )

    get "/oauth2/mcp/authorize",
        params: {
          client_id: client.client_id,
          redirect_uri: client.redirect_uris.first,
          response_type: "code",
          code_challenge: "a" * 43,
          code_challenge_method: "S256",
          resource: DiscourseMcp.resource_url,
          scope: "mcp:profile:read",
        }

    expect(response.status).to eq(200)
    expect(response.headers["X-Frame-Options"]).to eq("DENY")
    expect(response.headers["Content-Security-Policy"]).to include("frame-ancestors 'none'")
  end

  it "keeps the link to the app that opened authorization in a popup" do
    sign_in(admin)
    client =
      McpOauthClient.create!(
        client_id: "popup-client",
        name: "Popup client",
        registration_type: "pre_registered",
        trust_state: "approved",
        redirect_uris: ["https://client.example.com/callback"],
      )
    params = {
      client_id: client.client_id,
      redirect_uri: client.redirect_uris.first,
      response_type: "code",
      code_challenge: "a" * 43,
      code_challenge_method: "S256",
      resource: DiscourseMcp.resource_url,
      scope: "mcp:profile:read",
    }

    get "/oauth2/mcp/authorize", params: params

    expect(response.status).to eq(200)
    expect(response.headers["Cross-Origin-Opener-Policy"]).to eq("unsafe-none")

    post "/oauth2/mcp/authorize", params: params.merge(decision: "approve")

    expect(response).to redirect_to(/\A#{Regexp.escape(client.redirect_uris.first)}\?code=/)
    expect(response.headers["Cross-Origin-Opener-Policy"]).to eq("unsafe-none")
  end

  it "rejects an authorization request without the initial scope" do
    sign_in(admin)
    client =
      McpOauthClient.create!(
        client_id: "missing-initial-scope-client",
        name: "Missing initial scope client",
        registration_type: "pre_registered",
        trust_state: "approved",
        redirect_uris: ["http://127.0.0.1/callback"],
      )

    get "/oauth2/mcp/authorize",
        params: {
          client_id: client.client_id,
          redirect_uri: client.redirect_uris.first,
          response_type: "code",
          code_challenge: "a" * 43,
          code_challenge_method: "S256",
          resource: DiscourseMcp.resource_url,
          scope: "mcp:content:read",
        }

    expect(response.status).to eq(403)
    expect(Nokogiri.HTML5(response.body).at_css("h1.title").text).to eq(
      I18n.t("mcp.oauth.missing_required_scope", scope_id: "mcp:profile:read"),
    )
    expect(response.headers["Cross-Origin-Opener-Policy"]).to eq(
      SiteSetting.cross_origin_opener_policy_header,
    )
  end

  it "explains when only some requested scopes can be granted" do
    sign_in(user)
    group = Fabricate(:group)
    group.add(user)
    McpGroupScope.create!(group:, scope: "mcp:profile:read")
    client =
      McpOauthClient.create!(
        client_id: "partial-consent-client",
        name: "Partial consent client",
        registration_type: "pre_registered",
        trust_state: "approved",
        redirect_uris: ["http://127.0.0.1/callback"],
      )

    get "/oauth2/mcp/authorize",
        params: {
          client_id: client.client_id,
          redirect_uri: client.redirect_uris.first,
          response_type: "code",
          code_challenge: "a" * 43,
          code_challenge_method: "S256",
          resource: DiscourseMcp.resource_url,
          scope: "mcp:profile:read mcp:content:read mcp:content:write",
        }

    expect(response.status).to eq(200)
    document = Nokogiri.HTML5(response.body)
    expect(
      document
        .css(".authorize-api-key__permissions .mcp-consent__scope")
        .map { |item| item["data-scope"] },
    ).to eq(["mcp:profile:read"])
    expect(document.at_css(".mcp-consent__withheld summary").text.squish).to eq(
      I18n.t("mcp.oauth.withheld_permissions", count: 2),
    )
    expect(
      document.css(".mcp-consent__withheld .mcp-consent__scope").map { |item| item["data-scope"] },
    ).to eq(%w[mcp:content:read mcp:content:write])
  end

  describe "consent page" do
    fab!(:client) do
      McpOauthClient.create!(
        client_id: "consent-page-copy-client",
        name: "Consent page copy client",
        registration_type: "pre_registered",
        trust_state: "approved",
        redirect_uris: %w[https://assistant.example.com/callback http://127.0.0.1/callback],
      )
    end

    before do
      McpGroupScope.ensure_admins!
      sign_in(admin)
    end

    def consent_page(scope:, redirect_uri: "https://assistant.example.com/callback")
      get "/oauth2/mcp/authorize",
          params: {
            client_id: client.client_id,
            redirect_uri:,
            response_type: "code",
            code_challenge: "a" * 43,
            code_challenge_method: "S256",
            resource: DiscourseMcp.resource_url,
            scope:,
          }

      expect(response.status).to eq(200)
      Nokogiri.HTML5(response.body)
    end

    it "describes permissions in plain words, split by how much they affect the site" do
      document = consent_page(scope: "mcp:profile:read mcp:content:write mcp:site-settings:write")

      expect(document.css(".mcp-consent__section-title").map(&:text)).to eq(
        [I18n.t("mcp.oauth.scope_sections.member"), I18n.t("mcp.oauth.scope_sections.manage")],
      )
      expect(
        document
          .css(".authorize-api-key__permissions .mcp-consent__scope")
          .map { |item| item.text.squish },
      ).to eq(
        [
          I18n.t("mcp.oauth.scopes.mcp_profile_read"),
          I18n.t("mcp.oauth.scopes.mcp_content_write"),
          I18n.t("mcp.oauth.scopes.mcp_site_settings_write"),
        ],
      )
    end

    it "shows a permission nobody described as the scope itself" do
      allow(DiscourseMcp::ScopePresenter).to receive(:label).and_call_original
      allow(DiscourseMcp::ScopePresenter).to receive(:label).with("mcp:content:read").and_return(
        nil,
      )

      document = consent_page(scope: "mcp:profile:read mcp:content:read")

      expect(document.at_css(".mcp-consent__scope[data-scope='mcp:content:read'] code").text).to eq(
        "mcp:content:read",
      )
    end

    it "only lists requested permissions that this site offers" do
      document = consent_page(scope: "mcp:profile:read totally:made-up")

      expect(document.text).not_to include("totally:made-up")
    end

    it "says where authorizing sends the person" do
      document = consent_page(scope: "mcp:profile:read")
      expect(document.at_css(".authorize-api-key__redirect-url strong").text).to eq(
        "assistant.example.com",
      )

      document =
        consent_page(scope: "mcp:profile:read", redirect_uri: "http://127.0.0.1:53682/callback")
      expect(document.at_css(".authorize-api-key__redirect-url").text.squish).to eq(
        I18n.t("mcp.oauth.redirect_local_html", host: "127.0.0.1:53682"),
      )
    end

    it "shows the app's name as text, without characters that change its direction" do
      client.update!(name: "Evil\u202E<img src=x>")

      document = consent_page(scope: "mcp:profile:read")

      expect(document.at_css("h1 bdi").text).to eq("Evil<img src=x>")
      expect(document.css(".mcp-consent img:not(.avatar)")).to be_empty
      expect(response.body).not_to include("\u202E")
    end
  end

  it "grants only the requested scopes available to the user" do
    sign_in(user)
    group = Fabricate(:group)
    group.add(user)
    McpGroupScope.create!(group:, scope: "mcp:profile:read")
    client =
      McpOauthClient.create!(
        client_id: "partial-grant-client",
        name: "Partial grant client",
        registration_type: "pre_registered",
        trust_state: "approved",
        redirect_uris: ["http://127.0.0.1/callback"],
      )

    post "/oauth2/mcp/authorize",
         params: {
           client_id: client.client_id,
           redirect_uri: client.redirect_uris.first,
           response_type: "code",
           code_challenge: "a" * 43,
           code_challenge_method: "S256",
           resource: DiscourseMcp.resource_url,
           scope: "mcp:profile:read mcp:content:read mcp:content:write",
           decision: "approve",
         }

    expect(response).to redirect_to(/\A#{Regexp.escape(client.redirect_uris.first)}\?code=/)
    expect(McpOauthAuthorization.find_by(user:, client:).scopes).to eq(["mcp:profile:read"])
  end

  it "authorizes a loopback redirect using the client's active port" do
    sign_in(admin)
    client =
      McpOauthClient.create!(
        client_id: "loopback-client",
        name: "Loopback client",
        registration_type: "pre_registered",
        trust_state: "approved",
        redirect_uris: ["http://127.0.0.1/callback"],
      )
    redirect_uri = "http://127.0.0.1:49152/callback"

    post "/oauth2/mcp/authorize",
         params: {
           client_id: client.client_id,
           redirect_uri: redirect_uri,
           response_type: "code",
           code_challenge: "a" * 43,
           code_challenge_method: "S256",
           resource: DiscourseMcp.resource_url,
           scope: "mcp:profile:read",
           decision: "approve",
         }

    expect(response).to redirect_to(/\A#{Regexp.escape(redirect_uri)}\?code=/)
  end

  it "shows consent when a metadata client supports public authentication as a choice" do
    sign_in(admin)
    client_id = "https://client.example.com/oauth/client.json"
    redirect_uri = "https://client.example.com/callback"
    SiteSetting.mcp_oauth_client_id_metadata_policy = "any_domain"
    stub_request(:get, client_id).to_return(
      status: 200,
      headers: {
        "Content-Type" => "application/json",
      },
      body: {
        "client_id" => client_id,
        "client_name" => "Metadata client",
        "redirect_uris" => [redirect_uri],
        "token_endpoint_auth_method" => "private_key_jwt",
        "token_endpoint_auth_methods_supported" => %w[none private_key_jwt],
      }.to_json,
    )

    get "/oauth2/mcp/authorize",
        params: {
          client_id:,
          redirect_uri:,
          response_type: "code",
          code_challenge: "a" * 43,
          code_challenge_method: "S256",
          resource: DiscourseMcp.resource_url,
          scope: "mcp:profile:read",
        }

    expect(response.status).to eq(200)
  end

  it "rejects metadata served through a redirect from an approved host", :aggregate_failures do
    sign_in(user)
    group = Fabricate(:group)
    group.add(user)
    McpGroupScope.create!(group:, scope: "mcp:profile:read")
    SiteSetting.mcp_oauth_client_id_metadata_policy = "approved_domains"
    SiteSetting.mcp_oauth_client_id_metadata_domains = "approved.example.com"
    client_id = "https://approved.example.com/oauth/client.json"
    redirect_uri = "https://other.example.com/callback"
    metadata_url = "https://other.example.com/client.json"
    stub_request(:get, client_id).to_return(status: 302, headers: { "Location" => metadata_url })
    metadata_request =
      stub_request(:get, metadata_url).to_return(
        status: 200,
        headers: {
          "Content-Type" => "application/json",
        },
        body: {
          client_id:,
          client_name: "Redirected client",
          redirect_uris: [redirect_uri],
        }.to_json,
      )
    params = {
      client_id:,
      redirect_uri:,
      response_type: "code",
      code_challenge: "a" * 43,
      code_challenge_method: "S256",
      resource: DiscourseMcp.resource_url,
      scope: "mcp:profile:read",
    }

    get("/oauth2/mcp/authorize", params:)
    expect(response.status).to eq(403)

    post "/oauth2/mcp/authorize", params: params.merge(decision: "approve")

    expect(response.status).to eq(403)
    expect(McpOauthClient.exists?(client_id:)).to eq(false)
    expect(McpOauthAuthorization.exists?(user:)).to eq(false)
    expect(metadata_request).not_to have_been_requested
  end

  it "rejects users without MCP access before registering a metadata client" do
    sign_in(user)
    client_id = "https://client.example.com/oauth/client.json"
    redirect_uri = "https://client.example.com/callback"
    SiteSetting.mcp_oauth_client_id_metadata_policy = "approved_domains"
    SiteSetting.mcp_oauth_client_id_metadata_domains = "client.example.com"
    allow(DiscourseMcp::OAuth::ClientResolver).to receive(:fetch_metadata).and_return(
      {
        "client_id" => client_id,
        "client_name" => "Metadata client",
        "redirect_uris" => [redirect_uri],
      },
    )

    get "/oauth2/mcp/authorize",
        params: {
          client_id:,
          redirect_uri:,
          response_type: "code",
          code_challenge: "a" * 43,
          code_challenge_method: "S256",
          resource: DiscourseMcp.resource_url,
          scope: "mcp:profile:read",
        }

    expect(response.status).to eq(403)
    expect(McpOauthClient.find_by(client_id:)).to eq(nil)
  end

  it "rate limits metadata lookups across unique client IDs" do
    sign_in(admin)
    SiteSetting.mcp_oauth_client_id_metadata_policy = "any_domain"
    RateLimiter.enable
    allow(DiscourseMcp::OAuth::ClientResolver).to receive(:fetch_metadata) do |uri|
      {
        "client_id" => uri.to_s,
        "client_name" => "Metadata client",
        "redirect_uris" => ["https://client.example.com/callback"],
      }
    end

    11.times do |index|
      get "/oauth2/mcp/authorize",
          params: {
            client_id: "https://client.example.com/oauth/client-#{index}.json",
            redirect_uri: "https://client.example.com/callback",
            response_type: "code",
            code_challenge: "a" * 43,
            code_challenge_method: "S256",
            resource: DiscourseMcp.resource_url,
            scope: "mcp:profile:read",
          }
    end

    expect(response.status).to eq(429)
  end
end
