# frozen_string_literal: true

RSpec.describe "Chat typing presence" do
  fab!(:category)
  fab!(:channel) { Fabricate(:category_channel, chatable: category) }
  fab!(:member) { Fabricate(:user, trust_level: TrustLevel[1]) }
  fab!(:outsider) { Fabricate(:user, trust_level: TrustLevel[0]) }

  let(:presence_name) { "/chat-reply/#{channel.id}" }
  let(:client_id) { SecureRandom.hex }

  before do
    SiteSetting.chat_enabled = true
    SiteSetting.enable_public_channels = true
    SiteSetting.chat_allowed_groups = "1|2|#{Group::AUTO_GROUPS[:trust_level_1]}"
    PresenceChannel.clear_all!
  end

  after { PresenceChannel.clear_all! }

  def enter_presence(channel_name = presence_name)
    post "/presence/update.json", params: { client_id:, present_channels: [channel_name] }
    response.parsed_body[channel_name]
  end

  def typing_user_ids(channel_name = presence_name)
    get "/presence/get", params: { channels: [channel_name] }
    expect(response.status).to eq(200)
    response.parsed_body[channel_name]&.dig("users")&.map { |user| user["id"] }
  end

  def published_presence_message
    MessageBus
      .track_publish("/presence#{presence_name}") { expect(enter_presence).to eq(true) }
      .first
  end

  def log_out(user)
    delete "/session/#{user.encoded_username}"
  end

  def message_bus_client(user = nil)
    return MessageBus::Client.new(client_id: "anonymous", message_bus: MessageBus) if user.nil?

    MessageBus::Client.new(
      client_id: user.username,
      user_id: user.id,
      group_ids:
        Chat.message_bus_group_ids_for(
          user.belonging_to_group_ids +
            [Group::AUTO_GROUPS[:logged_in_users], Group::AUTO_GROUPS[:everyone]],
        ),
      message_bus: MessageBus,
    )
  end

  it "does not expose typing users to anonymous visitors" do
    sign_in(member)
    expect(enter_presence).to eq(true)

    log_out(member)

    get "/chat/api/channels/#{channel.id}/messages.json"
    expect(response.status).to eq(403)

    expect(typing_user_ids).to be_nil
  end

  it "does not let users outside chat_allowed_groups enter or read typing presence" do
    expect(outsider.guardian.can_chat?).to eq(false)

    sign_in(outsider)

    expect(enter_presence).to eq(false)
    expect(typing_user_ids).to be_nil
  end

  it "keeps typing presence available to chat-eligible members" do
    sign_in(member)
    expect(enter_presence).to eq(true)
    expect(typing_user_ids).to contain_exactly(member.id)
  end

  it "restricts the typing presence MessageBus stream to chat-eligible users" do
    sign_in(member)

    message = published_presence_message
    expect(message.group_ids).to contain_exactly(*Chat.message_bus_allowed_group_ids)
    expect(message.user_ids).to be_nil
    expect(message_bus_client.allowed?(message)).to eq(false)
    expect(message_bus_client(member).allowed?(message)).to eq(true)
    expect(message_bus_client(outsider).allowed?(message)).to eq(false)
  end

  it "applies the same audience to the thread typing presence channel" do
    thread = Fabricate(:chat_thread, channel: channel)
    thread_presence_name = "/chat-reply/#{channel.id}/thread/#{thread.id}"

    sign_in(member)
    expect(enter_presence(thread_presence_name)).to eq(true)
    expect(typing_user_ids(thread_presence_name)).to contain_exactly(member.id)

    log_out(member)

    expect(typing_user_ids(thread_presence_name)).to be_nil
  end

  context "when anonymous visitors can access public channels" do
    before { SiteSetting.chat_allowed_groups = "1|2|4|10" }

    it "exposes typing presence to anonymous visitors" do
      sign_in(member)
      expect(enter_presence).to eq(true)

      log_out(member)

      expect(typing_user_ids).to contain_exactly(member.id)
    end
  end

  context "when chat is allowed for everyone" do
    before { SiteSetting.chat_allowed_groups = Group::AUTO_GROUPS[:everyone] }

    it "exposes typing presence to logged-in users but not anonymous visitors" do
      sign_in(outsider)
      expect(enter_presence).to eq(true)
      expect(typing_user_ids).to contain_exactly(outsider.id)

      log_out(outsider)

      expect(typing_user_ids).to be_nil
    end
  end

  context "for a read-restricted category channel" do
    fab!(:category_group, :group)
    fab!(:category) { Fabricate(:private_category, group: category_group) }
    fab!(:channel) { Fabricate(:category_channel, chatable: category) }
    fab!(:non_member) { Fabricate(:user, trust_level: TrustLevel[1]) }

    before do
      category_group.add(member)
      category_group.add(outsider)
    end

    it "keeps typing presence for category members who can chat" do
      sign_in(member)

      expect(enter_presence).to eq(true)
      expect(typing_user_ids).to contain_exactly(member.id)
    end

    it "does not expose typing presence to users who cannot see the category" do
      sign_in(non_member)

      expect(typing_user_ids).to be_nil
    end

    it "does not let category members outside chat_allowed_groups enter or read typing presence" do
      sign_in(outsider)

      expect(enter_presence).to eq(false)
      expect(typing_user_ids).to be_nil
    end

    it "does not deliver typing presence to category members outside chat_allowed_groups" do
      sign_in(member)

      message = published_presence_message
      expect(message_bus_client(member).allowed?(message)).to eq(true)
      expect(message_bus_client(outsider).allowed?(message)).to eq(false)
    end
  end
end
