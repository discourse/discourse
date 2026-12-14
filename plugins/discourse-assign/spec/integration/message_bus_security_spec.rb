# frozen_string_literal: true

RSpec.describe "discourse-assign MessageBus security" do
  fab!(:moderator)
  fab!(:recipient) { Fabricate(:user, refresh_auto_groups: true) }
  fab!(:topic) { Fabricate(:private_message_topic, user: moderator, recipient: recipient) }
  fab!(:assignment) { Fabricate(:topic_assignment, topic: topic, assigned_to: moderator) }

  before do
    SiteSetting.assign_enabled = true
    SiteSetting.unassign_on_close = true
  end

  it "does not expose closing an assigned private message to anonymous MessageBus clients" do
    channel = "/topic/#{topic.id}"
    message_id = MessageBus.last_id(channel)

    sign_in(moderator)
    put "/t/#{topic.id}/status.json", params: { status: "closed", enabled: "true" }

    expect(response.status).to eq(200)
    expect(topic.reload).to be_closed

    cookies.to_hash.keys.each { |key| cookies.delete(key) }
    post "/message-bus/poll?dlp=t", params: { channel => message_id }

    expect(response.status).to eq(200)
    expect(topic_reload_messages(channel)).to be_empty

    sign_in(recipient)
    post "/message-bus/poll?dlp=t", params: { channel => message_id }

    expect(response.status).to eq(200)
    expect(topic_reload_messages(channel)).to contain_exactly(
      include("data" => include("reload_topic" => true, "refresh_stream" => true)),
    )
  end

  it "uses the committed category's audience when closing an assigned topic" do
    public_category = Fabricate(:category)
    public_topic = Fabricate(:topic_with_op, category: public_category, user: moderator)
    assignment = Fabricate(:topic_assignment, topic: public_topic, assigned_to: moderator)
    access_group = Fabricate(:group)
    access_group.add(moderator)
    secured_category = Fabricate(:private_category, group: access_group)
    channel = "/topic/#{public_topic.id}"
    message_id = MessageBus.last_id(channel)
    refresh = { reload_topic: true, refresh_stream: true }

    messages =
      MessageBus.track_publish(channel) do
        Topic.transaction(requires_new: true) do
          public_topic.update_status("closed", true, moderator)
          Topic.find(public_topic.id).update!(category: secured_category)

          expect(public_topic.category).to eq(public_category)
          expect(MessageBus.backlog(channel, message_id).map(&:data)).not_to include(refresh)
        end
      end

    expect(messages.select { |message| message.data == refresh }).to contain_exactly(
      have_attributes(group_ids: [access_group.id], user_ids: nil),
    )
    expect(public_topic.reload.category).to eq(secured_category)
    expect(public_topic).to be_closed
    expect(assignment.reload).not_to be_active
  end

  def topic_reload_messages(channel)
    response.parsed_body.select do |message|
      message["channel"] == channel &&
        message["data"] == { "reload_topic" => true, "refresh_stream" => true }
    end
  end
end
