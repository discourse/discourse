# frozen_string_literal: true

RSpec.describe "Live speak invitations" do
  fab!(:admin)
  fab!(:room_owner) { Fabricate(:user, trust_level: TrustLevel[2]) }
  fab!(:listener) { Fabricate(:user, trust_level: TrustLevel[2]) }
  fab!(:other_listener) { Fabricate(:user, trust_level: TrustLevel[2]) }
  fab!(:room) do
    Fabricate(:live_room, creator: room_owner, public: true, room_type: Live::Room::ROOM_TYPE_STAGE)
  end

  before do
    SiteSetting.live_enabled = true
    SiteSetting.live_allowed_groups =
      "#{Group::AUTO_GROUPS[:anonymous_users]}|#{Group::AUTO_GROUPS[:logged_in_users]}"
    SiteSetting.live_create_room_allowed_groups = "#{Group::AUTO_GROUPS[:trust_level_2]}"
    Live::ParticipantTracker.add(room.id, listener.id)
    Live::ParticipantTracker.update_metadata(
      room.id,
      listener.id,
      role: "participant",
      is_muted: true,
    )
    @listener_session_id =
      Live::ParticipantTracker.create_participant_session!(room.id, listener.id)
  end

  after { Live::ParticipantTracker.clear(room.id) }

  it "lets a moderator invite a present listener and lets the listener accept as a session-only speaker" do
    sign_in(room_owner)

    messages =
      MessageBus.track_publish(Live.room_channel(room.id)) do
        post "/live/rooms/#{room.id}/invite_to_speak.json", params: { user_id: listener.id }
      end

    expect(response.status).to eq(204)
    expect(Live::ParticipantTracker.speak_invitation(room.id, listener.id)).to be_present
    invite_msg = messages.find { |m| m.data[:type] == "speak_invitation" }
    expect(invite_msg.data[:invited]).to eq(true)
    expect(invite_msg.data[:user_id]).to eq(listener.id)

    sign_in(listener)
    post "/live/rooms/#{room.id}/accept_speak_invitation.json",
         params: {
           participant_session_id: @listener_session_id,
         }

    expect(response.status).to eq(204)
    expect(room.room_memberships.where(user: listener)).to be_empty
    expect(Live::ParticipantTracker.session_speaker?(room.id, listener.id)).to eq(true)
    expect(Live::ParticipantTracker.speak_invitation(room.id, listener.id)).to be_nil
    expect(Live::ParticipantTracker.get_metadata(room.id, listener.id)[:role]).to eq("speaker")
  end
end
