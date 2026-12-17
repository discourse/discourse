# frozen_string_literal: true

describe McpUserAuthorizationsController do
  fab!(:user)
  fab!(:group)
  fab!(:other_group, :group)

  before do
    sign_in(user)
    SiteSetting.mcp_server_enabled = true
    group.add(user)
    other_group.add(user)
  end

  it "returns effective status and token usage without loading tokens" do
    McpGroupScope.create!(group: group, scope: "mcp:profile:read")
    McpGroupScope.create!(group: other_group, scope: "mcp:profile:read")
    client =
      McpOauthClient.create!(
        client_id: "user-authorizations-spec-client",
        name: "User authorizations spec client",
        registration_type: "pre_registered",
        trust_state: "approved",
        redirect_uris: ["http://127.0.0.1/callback"],
      )
    authorization =
      DiscourseMcp::OAuth::AuthorizationGrant.create!(
        user: user,
        client: client,
        redirect_uri: client.redirect_uris.first,
        requested_scopes: ["mcp:profile:read"],
      )

    freeze_time
    [
      { expires_at: 1.hour.from_now, last_used_at: nil },
      { expires_at: Time.zone.now, last_used_at: 2.hours.ago },
      { expires_at: 1.hour.from_now, revoked_at: 1.minute.ago, last_used_at: 1.hour.ago },
    ].each do |attributes|
      raw = McpOauthAccessToken.issue!(authorization: authorization)
      McpOauthAccessToken.find_by!(token_hash: McpOauthAccessToken.digest(raw)).update!(attributes)
    end

    McpGroupScope.where(group: group).delete_all
    instantiated_tokens = 0
    subscriber = ->(*args) do
      payload = args.last
      instantiated_tokens += payload[:record_count] if payload[:class_name] == "McpOauthAccessToken"
    end
    ActiveSupport::Notifications.subscribed(subscriber, "instantiation.active_record") do
      get "/u/#{user.username}/preferences/mcp-authorizations.json"
    end
    expect(instantiated_tokens).to eq(0)
    usage = response.parsed_body.fetch("authorizations").first
    expect(usage["token_count"]).to eq(1)
    expect(Time.zone.parse(usage["last_used_at"])).to eq_time(1.hour.ago)
    expect(response.parsed_body.dig("authorizations", 0, "status")).to eq("active")

    McpGroupScope.where(group: other_group).delete_all
    get "/u/#{user.username}/preferences/mcp-authorizations.json"
    expect(response.parsed_body.dig("authorizations", 0, "status")).to eq("access_removed")
  end
end
