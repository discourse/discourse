# frozen_string_literal: true

describe "MCP chat notification access" do
  fab!(:user) { Fabricate(:user, refresh_auto_groups: true) }
  fab!(:other_user, :user)
  fab!(:group)
  fab!(:public_notification) { Fabricate(:notification, user:) }
  fab!(:channel, :category_channel)
  fab!(:root_message) do
    Fabricate(
      :chat_message,
      chat_channel: channel,
      user: other_user,
      message: "Chat thread root message secret",
    )
  end
  fab!(:thread) { Fabricate(:chat_thread, channel:, original_message: root_message) }
  fab!(:thread_reply) { Fabricate(:chat_message, chat_channel: channel, thread:, user: other_user) }

  before do
    SiteSetting.chat_enabled = true
    SiteSetting.chat_allowed_groups = Group::AUTO_GROUPS[:everyone]
    SiteSetting.mcp_server_enabled = true
    group.add(user)
    channel.update!(threading_enabled: true)
    Fabricate(
      :user_chat_channel_membership,
      user:,
      chat_channel: channel,
      following: true,
      notification_level: Chat::UserChatChannelMembership::NOTIFICATION_LEVELS[:always],
    )
    thread.add(user, notification_level: Chat::NotificationLevels.all[:watching])
    Jobs::Chat::NotifyWatching.new.execute(chat_message_id: thread_reply.id)
  end

  def authorize(*extra_scopes)
    scopes = %w[mcp:profile:read mcp:content:read] + extra_scopes
    scopes.each { |scope| McpGroupScope.find_or_create_by!(group:, scope:) }
    client =
      McpOauthClient.create!(
        client_id: SecureRandom.hex,
        name: "Chat notification scope test client",
        registration_type: "pre_registered",
        trust_state: "approved",
        redirect_uris: ["http://127.0.0.1/callback"],
      )
    authorization =
      DiscourseMcp::OAuth::AuthorizationGrant.create!(
        user:,
        client:,
        redirect_uri: client.redirect_uris.first,
        requested_scopes: scopes,
      )
    @token = McpOauthAccessToken.issue!(authorization:)
  end

  def call_tool(name, arguments = {})
    McpPrimitive.find_or_create_by!(kind: "tool", identifier: name) do |primitive|
      primitive.enabled = true
    end
    post "/mcp",
         params: {
           jsonrpc: "2.0",
           id: 1,
           method: "tools/call",
           params: {
             name:,
             arguments:,
           },
         }.to_json,
         headers: {
           "HTTP_AUTHORIZATION" => "Bearer #{@token}",
           "CONTENT_TYPE" => "application/json",
           "HTTP_ACCEPT" => "application/json, text/event-stream",
           "HTTP_MCP_PROTOCOL_VERSION" => DiscourseMcp::LEGACY_PROTOCOL_VERSION,
         }
  end

  it "filters watched chat thread notifications before the limit without the chat read scope" do
    authorize

    call_tool("discourse_notification_list", limit: 1)

    expect(response.status).to eq(200)
    notifications = response.parsed_body.dig("result", "structuredContent", "notifications")
    expect(response.body).not_to include("Chat thread root message secret")
    expect(notifications.pluck("id")).to eq([public_notification.id])
  end

  it "lists watched chat thread notifications when the chat read scope is granted" do
    authorize("chat:read")

    call_tool("discourse_notification_list", limit: 1)

    expect(response.status).to eq(200)
    notifications = response.parsed_body.dig("result", "structuredContent", "notifications")
    expect(notifications.sole).to include(
      "notification_type" => Notification.types[:chat_watched_thread],
    )
    expect(notifications.sole.dig("data", "description")).to eq("Chat thread root message secret")
  end

  it "checks Chat and private-message scopes before showing a direct-message reviewable" do
    user.update!(moderator: true)
    Group.refresh_automatic_groups_for_user!(user)
    direct_message = Fabricate(:direct_message_channel, users: [user, other_user])
    message = Fabricate(:chat_message, chat_channel: direct_message, user: other_user)
    reviewable =
      Fabricate(
        :chat_reviewable_message,
        target: message,
        payload: {
          message_cooked: message.cooked,
        },
      )
    ReviewableNote.create!(
      reviewable:,
      user: other_user,
      content: "@#{user.username} please review",
    )

    authorize("mcp:moderation:read", "mcp:private-messages:read")

    call_tool("discourse_get_reviewable", reviewable_id: reviewable.id)
    expect(response.status).to eq(403)
    expect(response.parsed_body.dig("error", "data", "required_scopes")).to eq(["chat:read"])

    call_tool("discourse_list_reviewables", status: "all")
    expect(
      response.parsed_body.dig("result", "structuredContent", "reviewables").pluck("id"),
    ).not_to include(reviewable.id)

    call_tool("discourse_notification_list")
    expect(
      response
        .parsed_body
        .dig("result", "structuredContent", "notifications")
        .filter_map { |item| item.dig("data", "reviewable_id") },
    ).not_to include(reviewable.id)

    authorize("mcp:moderation:read", "mcp:private-messages:read", "chat:read")

    call_tool("discourse_get_reviewable", reviewable_id: reviewable.id)
    expect(response.parsed_body.dig("result", "structuredContent", "reviewable", "id")).to eq(
      reviewable.id,
    )
  end
end
