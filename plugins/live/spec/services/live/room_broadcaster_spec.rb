# frozen_string_literal: true

RSpec.describe Live::RoomBroadcaster do
  fab!(:participant, :user)
  fab!(:room) { Fabricate(:live_room, public: true) }

  before { SiteSetting.live_enabled = true }

  describe ".publish_participants" do
    it "reaches anonymous subscribers through the anonymous_users pseudogroup when they are admitted" do
      SiteSetting.live_allowed_groups =
        "#{Group::AUTO_GROUPS[:anonymous_users]}|#{Group::AUTO_GROUPS[:logged_in_users]}"
      Live::ParticipantTracker.add(room.id, participant.id)

      messages =
        MessageBus.track_publish(Live.room_channel(room.id)) do
          described_class.publish_participants(room)
        end

      expect(messages.size).to eq(1)
      expect(messages.first.group_ids).to contain_exactly(
        Group::AUTO_GROUPS[:anonymous_users],
        Group::AUTO_GROUPS[:logged_in_users],
      )

      anonymous_client =
        MessageBus::Client.new(
          client_id: "anonymous",
          audience_ids: {
            user: nil,
            group: [Group::AUTO_GROUPS[:anonymous_users]],
          },
        )
      expect(anonymous_client.allowed?(messages.first)).to eq(true)
    end

    it "targets logged-in subscribers, never anonymous ones, when allowed groups are logged_in_users" do
      SiteSetting.live_allowed_groups = Group::AUTO_GROUPS[:logged_in_users].to_s
      Live::ParticipantTracker.add(room.id, participant.id)

      messages =
        MessageBus.track_publish(Live.room_channel(room.id)) do
          described_class.publish_participants(room)
        end

      expect(messages.first.group_ids).to contain_exactly(Group::AUTO_GROUPS[:logged_in_users])

      anonymous_client =
        MessageBus::Client.new(
          client_id: "anonymous",
          audience_ids: {
            user: nil,
            group: [Group::AUTO_GROUPS[:anonymous_users]],
          },
        )
      expect(anonymous_client.allowed?(messages.first)).to eq(false)
    end

    it "targets allowed groups plus current participants when access is restricted" do
      group = Fabricate(:group)
      SiteSetting.live_allowed_groups = group.id.to_s
      Live::ParticipantTracker.add(room.id, participant.id)

      messages =
        MessageBus.track_publish(Live.room_channel(room.id)) do
          described_class.publish_participants(room)
        end

      expect(messages.first.group_ids).to contain_exactly(group.id)
      expect(messages.first.user_ids).to contain_exactly(participant.id)
    end

    it "targets members plus current participants for private rooms" do
      private_room = Fabricate(:live_room, public: false)
      Live::ParticipantTracker.add(private_room.id, participant.id)

      messages =
        MessageBus.track_publish(Live.room_channel(private_room.id)) do
          described_class.publish_participants(private_room)
        end

      expect(messages.first.user_ids).to contain_exactly(private_room.creator_id, participant.id)
    end

    it "stamps each participant with their own media entitlements" do
      SiteSetting.live_video_allowed_groups = Group::AUTO_GROUPS[:logged_in_users]
      SiteSetting.live_screen_share_allowed_groups = ""
      Live::ParticipantTracker.add(room.id, participant.id)

      messages =
        MessageBus.track_publish(Live.room_channel(room.id)) do
          described_class.publish_participants(room)
        end

      expect(messages.first.data[:participants]).to contain_exactly(
        include(id: participant.id, can_publish_video: true, can_screen_share: false),
      )
    end
  end

  describe ".participant_entries file permissions" do
    it "overrides spoofed metadata with server-attested membership even without room video" do
      group = Fabricate(:group)
      SiteSetting.live_file_transfer_allowed_groups = group.id
      room.update!(video_enabled: false)
      metadata = { participant.id => { can_send_files: true } }
      entries = -> do
        described_class.participant_entries(
          room,
          [User.find(participant.id)],
          guardian: Guardian.new(nil),
          metadata: metadata,
        )
      end
      expect(entries.call.first[:can_send_files]).to eq(false)
      group.add(participant)
      expect(entries.call.first[:can_send_files]).to eq(true)
      metadata[participant.id][:can_send_files] = false
      expect(entries.call.first[:can_send_files]).to eq(true)
      group.remove(participant)
      expect(entries.call.first[:can_send_files]).to eq(false)
      SiteSetting.live_file_transfer_allowed_groups = Group::AUTO_GROUPS[:logged_in_users]
      expect(entries.call.first[:can_send_files]).to eq(true)
      SiteSetting.live_allowed_groups = Fabricate(:group).id
      expect(entries.call.first[:can_send_files]).to eq(false)
      SiteSetting.live_allowed_groups = Group::AUTO_GROUPS[:logged_in_users]
      SiteSetting.live_file_transfer_allowed_groups = ""
      expect(entries.call.first[:can_send_files]).to eq(false)
    end

    it "attests staff file types only for staff senders" do
      SiteSetting.live_file_transfer_allowed_groups = Group::AUTO_GROUPS[:logged_in_users]
      metadata = { participant.id => { can_send_staff_file_types: true } }
      entry = -> do
        described_class.participant_entries(
          room,
          [User.find(participant.id)],
          guardian: Guardian.new(nil),
          metadata: metadata,
        ).first
      end

      expect(entry.call).to include(can_send_files: true, can_send_staff_file_types: false)

      participant.update!(moderator: true)
      expect(entry.call).to include(can_send_staff_file_types: true)

      SiteSetting.live_file_transfer_allowed_groups = ""
      expect(entry.call).to include(can_send_staff_file_types: false)
    end
  end

  describe ".publish_hand_raise" do
    fab!(:second_participant, :user)

    it "publishes the hand event to exactly the tracked participants" do
      Live::ParticipantTracker.add(room.id, participant.id)
      Live::ParticipantTracker.add(room.id, second_participant.id)
      raised_at = Time.now.to_f

      messages =
        MessageBus.track_publish(Live.room_channel(room.id)) do
          described_class.publish_hand_raise(
            room,
            participant.id,
            raised: true,
            raised_at: raised_at,
            reason: "raised",
          )
        end

      expect(messages.size).to eq(1)
      message = messages.first
      expect(message.user_ids).to contain_exactly(participant.id, second_participant.id)
      expect(message.data).to eq(
        type: "hand_raise",
        room_id: room.id,
        user_id: participant.id,
        raised: true,
        raised_at: raised_at,
        reason: "raised",
      )
    end

    it "does not publish when the room has no participants" do
      messages =
        MessageBus.track_publish(Live.room_channel(room.id)) do
          described_class.publish_hand_raise(
            room,
            participant.id,
            raised: false,
            reason: "withdrawn",
          )
        end

      expect(messages).to be_empty
    end
  end
end
