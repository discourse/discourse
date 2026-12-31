# frozen_string_literal: true

RSpec.describe "Private livestream event chat authorization" do
  fab!(:category)
  fab!(:board, :group)
  fab!(:alice) { Fabricate(:user, refresh_auto_groups: true) }
  fab!(:mallory) { Fabricate(:user, trust_level: TrustLevel[0], refresh_auto_groups: true) }
  fab!(:moderator)
  fab!(:admin)

  let(:secret) { "BOARD-SECRET-31 we vote on the layoffs" }
  let(:crawler_headers) do
    { "User-Agent" => "Mozilla/5.0 (compatible; Googlebot/2.1; +http://www.google.com/bot.html)" }
  end

  before do
    SiteSetting.discourse_events_enabled = true
    SiteSetting.discourse_post_event_enabled = true
    SiteSetting.chat_enabled = true
    SiteSetting.enable_public_channels = true
    SiteSetting.chat_allowed_groups =
      Group::AUTO_GROUPS.values_at(:anonymous_users, :trust_level_0).join("|")
    SiteSetting.login_required = false
    Jobs.run_later!
    board.add(alice)
  end

  def create_livestream(status: :private, user: admin, in_category: nil)
    topic = Fabricate(:topic, category: in_category || category, user:)
    post = Fabricate(:post, topic:)
    DiscourseEvents::Events::Event.create!(
      id: post.id,
      original_starts_at: 1.hour.from_now,
      original_ends_at: 2.hours.from_now,
      location: "https://www.youtube.com/live/abc123",
      status: DiscourseEvents::Events::Event.statuses[status],
      raw_invitees: status == :private ? [board.name] : nil,
      livestream: true,
    )
    topic.reload
  end

  def livestream_with_invitee_message(status: :private)
    topic = create_livestream(status:)
    channel = topic.topic_chat_channel.chat_channel
    Fabricate(:chat_message, chat_channel: channel, user: alice, message: secret)
    [topic, channel]
  end

  it "does not list the channel to an uninvited member" do
    _, channel = livestream_with_invitee_message

    sign_in(mallory)

    get "/chat/api/channels.json", params: { filter: "" }

    expect(response.status).to eq(200)
    expect(response.parsed_body["channels"].map { |c| c["id"] }).not_to include(channel.id)
  end

  it "does not show the channel's chat notifications to an uninvited member" do
    _, channel = livestream_with_invitee_message
    Fabricate(
      :notification,
      user: mallory,
      topic: nil,
      notification_type: Notification.types[:chat_mention],
      data: { chat_channel_id: channel.id }.to_json,
    )

    expect(Notification::Feed.new(mallory).notifications).to be_empty
  end

  it "does not serve the channel's messages to an uninvited member" do
    _, channel = livestream_with_invitee_message

    sign_in(mallory)

    get "/chat/api/channels/#{channel.id}/messages.json"

    expect(response.status).not_to eq(200)
    expect(response.body).not_to include(secret)
  end

  it "does not let an uninvited member join or post in the channel" do
    _, channel = livestream_with_invitee_message

    sign_in(mallory)

    post "/chat/api/channels/#{channel.id}/memberships/me"
    expect(response.status).not_to eq(200)

    post "/chat/#{channel.id}.json", params: { message: "mallory was here" }
    expect(response.status).not_to eq(200)
    expect(Chat::Message.where(chat_channel: channel, user: mallory)).to be_empty
  end

  it "does not list or serve the channel to anonymous visitors" do
    _, channel = livestream_with_invitee_message

    get "/chat/api/me/channels.json"
    expect(response.status).to eq(200)
    expect(response.parsed_body["public_channels"].map { |c| c["id"] }).not_to include(channel.id)

    get "/chat/api/channels/#{channel.id}/messages.json"
    expect(response.status).not_to eq(200)
    expect(response.body).not_to include(secret)
  end

  it "does not render the channel or list it for crawlers" do
    topic, channel = livestream_with_invitee_message

    get "/chat/c/-/#{channel.id}", headers: crawler_headers
    expect(response.status).to eq(404)
    expect(response.body).not_to include(secret)

    get "/chat", headers: crawler_headers
    expect(response.status).to eq(200)
    expect(response.body).not_to include(topic.title)
  end

  it "cuts off a member removed from the invited groups, even with an existing membership" do
    _, channel = livestream_with_invitee_message
    board.add(mallory)

    sign_in(mallory)
    post "/chat/api/channels/#{channel.id}/memberships/me"
    expect(response.status).to eq(200)
    post "/chat/#{channel.id}.json", params: { message: "mallory was here" }
    expect(response.status).to eq(200)

    board.remove(mallory)

    get "/chat/api/channels/#{channel.id}/messages.json"
    expect(response.status).not_to eq(200)
    expect(response.body).not_to include(secret)

    post "/chat/#{channel.id}.json", params: { message: "still here" }
    expect(response.status).not_to eq(200)
    expect(Chat::Message.where(chat_channel: channel, user: mallory).pluck(:message)).to eq(
      ["mallory was here"],
    )
  end

  it "keeps the channel readable and writable for invited members" do
    _, channel = livestream_with_invitee_message

    sign_in(alice)

    get "/chat/api/channels.json", params: { filter: "" }
    expect(response.status).to eq(200)
    expect(response.parsed_body["channels"].map { |c| c["id"] }).to include(channel.id)

    get "/chat/api/channels/#{channel.id}/messages.json"
    expect(response.status).to eq(200)
    expect(response.body).to include(secret)

    post "/chat/api/channels/#{channel.id}/memberships/me"
    expect(response.status).to eq(200)

    post "/chat/#{channel.id}.json", params: { message: "hello from the board" }
    expect(response.status).to eq(200)
    expect(Chat::Message.where(chat_channel: channel, user: alice).count).to eq(2)
  end

  it "keeps staff able to moderate the channel" do
    _, channel = livestream_with_invitee_message
    message = Chat::Message.find_by(chat_channel: channel, user: alice)

    sign_in(moderator)

    get "/chat/api/channels/#{channel.id}/messages.json"
    expect(response.status).to eq(200)
    expect(response.body).to include(secret)

    delete "/chat/api/channels/#{channel.id}/messages/#{message.id}.json"
    expect(response.status).to eq(200)
    expect(message.reload.deleted_at).to be_present
  end

  it "does not serve a restricted category's channel to invitees without category access" do
    employees = Fabricate(:group)
    restricted = Fabricate(:category)
    restricted.set_permissions(employees => :full)
    restricted.save!
    topic = create_livestream(in_category: restricted)
    channel = topic.topic_chat_channel.chat_channel
    Fabricate(:chat_message, chat_channel: channel, user: alice, message: secret)
    board.add(mallory)

    sign_in(mallory)

    get "/chat/api/channels/#{channel.id}/messages.json"
    expect(response.status).not_to eq(200)
    expect(response.body).not_to include(secret)
  end

  it "does not fan out an invitee's message to invitees outside a restricted category" do
    employees = Fabricate(:group)
    restricted = Fabricate(:category)
    restricted.set_permissions(employees => :full)
    restricted.save!
    topic = create_livestream(in_category: restricted)
    channel = topic.topic_chat_channel.chat_channel
    board.add(mallory)
    employees.add(alice)

    sign_in(alice)

    post "/chat/api/channels/#{channel.id}/memberships/me"
    expect(response.status).to eq(200)

    publications =
      MessageBus.track_publish("/chat/#{channel.id}") do
        post "/chat/#{channel.id}.json", params: { message: "hello from the board" }
      end

    expect(response.status).to eq(200)
    audience = publications.first
    expect(audience.user_ids).to include(alice.id)
    expect(audience.user_ids).not_to include(mallory.id)
    expect(audience.group_ids).not_to include(
      Chat.restricted_category_message_bus_audience_id(board.id),
    )
  end

  it "requires the event invitation as well as delegated access for live chat" do
    SiteSetting.enable_category_moderation_acl = true
    restricted = Fabricate(:private_category, group: Fabricate(:group))
    channel = create_livestream(in_category: restricted).topic_chat_channel.chat_channel
    AccessControlList.bulk_insert_flattened_acl!(
      [AccessControlList.flat_acl_for(mallory, "manage_private_spaces")],
      restricted,
      "core",
    )
    message = Fabricate(:chat_message, chat_channel: channel, user: admin)
    published =
      MessageBus
        .track_publish("/chat/#{channel.id}") { Chat::Publisher.publish_edit!(channel, message) }
        .first

    expect(MessageBus.client_for(mallory).allowed?(published)).to eq(false)
    board.add(mallory)
    invited = MessageBus.client_for(mallory)
    expect(invited.allowed?(published)).to eq(true)
    board.remove(mallory)
    expect(invited.allowed?(published)).to eq(false)
  end

  it "keeps public livestream chats readable by anonymous visitors" do
    _, channel = livestream_with_invitee_message(status: :public)

    get "/chat/api/me/channels.json"
    expect(response.parsed_body["public_channels"].map { |c| c["id"] }).to include(channel.id)

    get "/chat/api/channels/#{channel.id}/messages.json"
    expect(response.status).to eq(200)
    expect(response.body).to include(secret)
  end

  it "follows the event's status when it changes" do
    topic, channel = livestream_with_invitee_message(status: :public)
    event = topic.first_post.event

    sign_in(mallory)

    event.update!(
      status: DiscourseEvents::Events::Event.statuses[:private],
      raw_invitees: [board.name],
    )
    get "/chat/api/channels/#{channel.id}/messages.json"
    expect(response.status).not_to eq(200)

    # Making the event public again opens the whole conversation, including
    # what was said while it was private.
    event.update!(status: DiscourseEvents::Events::Event.statuses[:public], raw_invitees: nil)
    get "/chat/api/channels/#{channel.id}/messages.json"
    expect(response.status).to eq(200)
    expect(response.body).to include(secret)
  end

  describe "removing the event" do
    def remove_event_by_edit(topic)
      sign_in(admin)
      put "/posts/#{topic.first_post.id}.json", params: { post: { raw: "The event is over." } }
      expect(response.status).to eq(200)
      expect(topic.first_post.reload.event).to be_nil
    end

    it "keeps the conversation, but only for staff" do
      topic, channel = livestream_with_invitee_message

      remove_event_by_edit(topic)

      get "/chat/api/channels/#{channel.id}/messages.json"
      expect(response.status).to eq(200)
      expect(response.body).to include(secret)

      [mallory, alice].each do |user|
        sign_in(user)
        get "/chat/api/channels.json", params: { filter: "" }
        expect(response.parsed_body["channels"].map { |c| c["id"] }).not_to include(channel.id)
        get "/chat/api/channels/#{channel.id}/messages.json"
        expect(response.status).not_to eq(200)
      end

      sign_out
      get "/chat/api/channels/#{channel.id}/messages.json"
      expect(response.status).not_to eq(200)
      expect(response.body).not_to include(secret)
    end

    it "does not delete a public event's channel or its messages" do
      topic, channel = livestream_with_invitee_message(status: :public)

      remove_event_by_edit(topic)

      expect(Chat::Channel.find_by(id: channel.id)).to be_present
      expect(channel.chat_messages.where(user: alice)).to be_present
    end
  end
end
