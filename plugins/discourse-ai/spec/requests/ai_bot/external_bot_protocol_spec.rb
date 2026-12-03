# frozen_string_literal: true

RSpec.describe "External bot protocol" do
  fab!(:admin)
  fab!(:author, :user)
  fab!(:bot) { Fabricate(:bot, interactive_bot: true, trust_level: 2, last_seen_at: nil) }
  fab!(:agent) do
    Fabricate(
      :ai_agent,
      external_bot: true,
      user: bot,
      allowed_group_ids: [Group::AUTO_GROUPS[:trust_level_0]],
    )
  end

  let(:client_id) { "external-bot-protocol" }

  before do
    enable_current_plugin
    SiteSetting.ai_bot_enabled = true
    SiteSetting.ai_bot_allowed_groups = Group::AUTO_GROUPS[:staff].to_s
    Group.refresh_automatic_groups_for_user!(author)
    sign_in(admin)
    post "/admin/plugins/discourse-ai/ai-agents/#{agent.id}/api-key.json"
    expect(response).to have_http_status(:created)
    @bot_headers = {
      "Api-Key" => response.parsed_body.fetch("generated_api_key"),
      "Api-Username" => bot.username,
    }
    sign_out
  end

  it "authenticates, receives a personal message, checks access, shows typing and replies" do
    get "/session/current.json", headers: @bot_headers.merge("Discourse-Present" => "true")
    expect(response).to have_http_status(:ok), response.body
    expect(response.parsed_body.dig("current_user", "id")).to eq(bot.id)
    expect(bot.reload.last_seen_at).to be_present

    channel = "/notification-alert/#{bot.id}"
    cursor = poll_cursor(channel)
    sign_in(author)
    post "/posts.json",
         params: {
           title: "A question for the external bot",
           raw: "Can you help me with my order?",
           target_recipients: bot.username,
           archetype: Archetype.private_message,
         }
    expect(response).to have_http_status(:ok), response.body
    original = Post.find(response.parsed_body.fetch("id"))
    Jobs::PostAlert.new.execute(post_id: original.id, new_record: true)
    sign_out

    alert = poll(channel, cursor).find { |frame| frame["channel"] == channel }.fetch("data")
    expect(alert).to include("topic_id" => original.topic_id, "post_number" => original.post_number)

    get "/t/#{alert.fetch("topic_id")}.json",
        params: {
          post_number: alert.fetch("post_number"),
        },
        headers: @bot_headers
    expect(response).to have_http_status(:ok), response.body
    post_data =
      response
        .parsed_body
        .dig("post_stream", "posts")
        .find { |entry| entry["post_number"] == alert["post_number"] }
    expect(post_data["username"]).to eq(author.username)

    check_access(post_data.fetch("username"))

    presence_channel = "/discourse-presence/reply/#{original.topic_id}"
    post "/presence/update",
         params: {
           client_id:,
           present_channels: [presence_channel],
         },
         headers: @bot_headers
    expect(response).to have_http_status(:ok), response.body
    expect(response.parsed_body).to eq(presence_channel => true)

    post "/posts.json",
         params: {
           topic_id: original.topic_id,
           raw: "Yes, I can help with your order.",
         },
         headers: @bot_headers
    expect(response).to have_http_status(:ok), response.body
    expect(response.parsed_body).to include("user_id" => bot.id, "topic_id" => original.topic_id)
    reply = Post.find(response.parsed_body.fetch("id"))

    sign_in(admin)
    get "/admin/plugins/discourse-ai/ai-agents/#{agent.id}/external.json"
    expect(response.parsed_body.dig("ai_agent", "setup", "last_replied_at")).to eq(
      reply.created_at.as_json,
    )
  end

  it "receives a chat mention, reads its author and replies in the same channel" do
    SiteSetting.chat_enabled = true
    SiteSetting.chat_allowed_groups = Group::AUTO_GROUPS[:everyone]
    channel = Fabricate(:chat_channel)
    channel.add(author)
    channel.add(bot)

    subscription = "/chat/notification-alert/#{bot.id}"
    cursor = poll_cursor(subscription)
    sign_in(author)
    Jobs.with_immediate_jobs do
      post "/chat/#{channel.id}.json",
           params: {
             message: "@#{bot.username} can you help with chat?",
           }
    end
    expect(response).to have_http_status(:ok), response.body
    message_id = response.parsed_body.fetch("message_id")
    sign_out

    alert =
      poll(subscription, cursor).find { |frame| frame["channel"] == subscription }.fetch("data")
    expect(alert).to include("channel_id" => channel.id, "chat_message_id" => message_id)

    get "/chat/api/channels/#{channel.id}/messages",
        params: {
          target_message_id: message_id,
        },
        headers: @bot_headers
    expect(response).to have_http_status(:ok), response.body
    message = response.parsed_body.fetch("messages").find { |entry| entry["id"] == message_id }
    expect(message.dig("user", "username")).to eq(author.username)
    check_access(message.dig("user", "username"))

    post "/chat/#{channel.id}.json",
         params: {
           message: "Yes, I can help with chat.",
           in_reply_to_id: message_id,
         },
         headers: @bot_headers
    expect(response).to have_http_status(:ok), response.body
    reply = channel.chat_messages.find(response.parsed_body.fetch("message_id"))
    expect(reply.user_id).to eq(bot.id)
  end

  def poll_cursor(channel)
    poll(channel, -1).find { |frame| frame["channel"] == "/__status" }.fetch("data").fetch(channel)
  end

  def poll(channel, cursor)
    post "/message-bus/#{client_id}/poll?dlp=t",
         params: {
           channel => cursor,
         },
         headers: @bot_headers
    expect(response).to have_http_status(:ok), response.body
    JSON.parse(response.body)
  end

  def check_access(username)
    get "/discourse-ai/ai-bot/check-access.json", params: { username: }, headers: @bot_headers
    expect(response).to have_http_status(:ok), response.body
    expect(response.parsed_body).to eq("allowed" => true)
  end
end
