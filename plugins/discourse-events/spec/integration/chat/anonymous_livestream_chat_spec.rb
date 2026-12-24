# frozen_string_literal: true

RSpec.describe "Anonymous livestream chat" do
  fab!(:current_user, :user)
  fab!(:tag) { Fabricate(:tag, name: "livestream") }
  fab!(:topic) { Fabricate(:topic, user: current_user, tags: [tag]) }
  fab!(:post) { Fabricate(:post, user: current_user, topic: topic, post_number: 1) }
  fab!(:event) do
    Fabricate(
      :event,
      post: post,
      location: "https://us06web.zoom.us/j/123456789?pwd=secret",
      livestream: true,
      original_starts_at: 5.minutes.ago.iso8601,
      original_ends_at: 1.hour.from_now.iso8601,
    )
  end

  before do
    SiteSetting.discourse_events_enabled = true
    SiteSetting.discourse_post_event_enabled = true
    SiteSetting.livestream_zoom_enabled = true
    SiteSetting.livestream_zoom_sdk_key = "sdk-key"
    SiteSetting.livestream_zoom_sdk_secret = "sdk-secret"
  end

  before do
    SiteSetting.enable_public_channels = true
    SiteSetting.chat_allowed_groups =
      Group::AUTO_GROUPS.values_at(:anonymous_users, :trust_level_0).join("|")
    event.update!(allow_anonymous_livestream: true)
  end

  it "withholds chat messages after the opening post is hidden" do
    channel_id = topic.topic_chat_channel.chat_channel_id

    get "/chat/api/channels/#{channel_id}/messages"
    expect(response.status).to eq(200)

    post.hide!(PostActionType.types[:spam])

    get "/chat/api/channels/#{channel_id}/messages"
    expect(response.status).to eq(403)
  end

  it "allows thread reads until the opening post is hidden" do
    channel = topic.topic_chat_channel.chat_channel
    channel.update!(threading_enabled: true)
    thread = Fabricate(:chat_thread, channel:)
    path = "/chat/api/channels/#{channel.id}/threads/#{thread.id}/messages"

    get path
    expect(response.status).to eq(200)

    post.hide!(PostActionType.types[:spam])

    get path
    expect(response.status).to eq(403)
  end
end
