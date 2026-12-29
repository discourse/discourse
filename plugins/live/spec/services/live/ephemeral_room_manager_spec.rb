# frozen_string_literal: true

RSpec.describe Live::EphemeralRoomManager do
  fab!(:creator, :user)
  fab!(:member, :user)

  before { SiteSetting.live_enabled = true }

  describe ".create!" do
    it "creates an ephemeral room with the creator as moderator and members as participants" do
      room = described_class.create!(creator: creator, name: "Call", members: [member, creator])

      expect(room.ephemeral).to eq(true)
      expect(room.public).to eq(false)
      expect(room.last_occupied_at).to be_present
      expect(room.room_memberships.moderator.pluck(:user_id)).to contain_exactly(creator.id)
      expect(room.member_ids).to contain_exactly(creator.id, member.id)
    end

    it "generates slugs that never collide with existing rooms of the same name" do
      persistent = Fabricate(:live_room, name: "Call")
      first = described_class.create!(creator: creator, name: "Call")
      second = described_class.create!(creator: creator, name: "Call")

      expect([persistent.slug, first.slug, second.slug].uniq.size).to eq(3)
      expect(first.slug).to start_with("call-")
    end

    it "makes all parties moderators when passed as such, so any of them can invite" do
      room = described_class.create!(creator: creator, name: "Call", moderators: [member, creator])

      expect(room.moderator_ids).to contain_exactly(creator.id, member.id)
      expect(member.guardian.can_manage_live_room?(room)).to eq(true)
    end

    it "keeps the moderator role for a user listed as both moderator and member" do
      room =
        described_class.create!(
          creator: creator,
          name: "Call",
          members: [member],
          moderators: [member],
        )

      expect(room.moderator_ids).to contain_exactly(creator.id, member.id)
    end

    it "caps how many live ephemeral rooms one creator can accumulate" do
      stub_const(described_class, :MAX_LIVE_ROOMS_PER_CREATOR, 2) do
        2.times { |i| described_class.create!(creator: creator, name: "Call #{i}") }

        expect { described_class.create!(creator: creator, name: "One too many") }.to raise_error(
          Discourse::InvalidAccess,
        )
        expect(Live::Room.ephemeral.where(creator_id: creator.id).count).to eq(2)
      end
    end

    it "does not count other creators' rooms against the cap" do
      stub_const(described_class, :MAX_LIVE_ROOMS_PER_CREATOR, 1) do
        described_class.create!(creator: member, name: "Someone else's call")

        expect(described_class.create!(creator: creator, name: "Call")).to be_persisted
      end
    end

    it "passes room attributes through" do
      room =
        described_class.create!(
          creator: creator,
          name: "Event stage",
          public: true,
          room_type: Live::Room::ROOM_TYPE_STAGE,
        )

      expect(room.public).to eq(true)
      expect(room.stage?).to eq(true)
    end

    it "does not broadcast a directory event" do
      messages =
        MessageBus.track_publish(Live.room_index_channel) do
          described_class.create!(creator: creator, name: "Call", members: [member])
        end

      expect(messages).to be_empty
    end
  end

  describe ".cleanup!" do
    fab!(:persistent_room, :live_room)

    before { SiteSetting.live_ephemeral_room_ttl_minutes = 30 }

    it "destroys an ephemeral room empty past the TTL and clears its live state" do
      room = Fabricate(:live_ephemeral_room, last_occupied_at: 31.minutes.ago)
      Live::ParticipantTracker.pin_transport!(room.id, "mesh")

      described_class.cleanup!

      expect(Live::Room.exists?(room.id)).to eq(false)
      expect(Live::ParticipantTracker.pinned_transport(room.id)).to be_nil
    end

    it "notifies the room members that the room is gone" do
      room = Fabricate(:live_ephemeral_room, last_occupied_at: 31.minutes.ago)

      messages = MessageBus.track_publish(Live.room_index_channel) { described_class.cleanup! }

      expect(messages.size).to eq(1)
      expect(messages.first.data[:type]).to eq(:destroyed)
      expect(messages.first.data[:room][:id]).to eq(room.id)
      expect(messages.first.user_ids).to include(room.creator_id)
    end

    it "uses created_at when the room was never occupied" do
      room = Fabricate(:live_ephemeral_room, last_occupied_at: nil, created_at: 31.minutes.ago)

      described_class.cleanup!

      expect(Live::Room.exists?(room.id)).to eq(false)
    end

    it "keeps an ephemeral room emptied more recently than the TTL" do
      room = Fabricate(:live_ephemeral_room, last_occupied_at: 5.minutes.ago)

      described_class.cleanup!

      expect(Live::Room.exists?(room.id)).to eq(true)
    end

    it "resets the clock on an occupied ephemeral room instead of destroying it" do
      room = Fabricate(:live_ephemeral_room, last_occupied_at: 31.minutes.ago)
      Live::ParticipantTracker.add(room.id, Fabricate(:user).id)

      described_class.cleanup!

      expect(room.reload.last_occupied_at).to be_within(1.minute).of(Time.current)
    end

    it "never touches persistent rooms" do
      persistent_room.update_column(:last_occupied_at, 2.days.ago)

      expect { described_class.cleanup! }.not_to change { Live::Room.persistent.count }
    end
  end

  describe ".destroy!" do
    it "refuses to tear down a persistent room" do
      room = Fabricate(:live_room)

      expect { described_class.destroy!(room) }.to raise_error(Discourse::InvalidParameters)
      expect(Live::Room.exists?(room.id)).to eq(true)
    end

    it "stops ingresses and retains failed deletions across ephemeral room cleanup" do
      SiteSetting.live_livekit_url = "wss://livekit.example.com"
      SiteSetting.live_livekit_api_key = "lk_api_key"
      SiteSetting.live_livekit_api_secret = "lk_api_secret"
      SiteSetting.live_livekit_room_policy = "all_rooms"
      SiteSetting.live_livekit_ingress_enabled = true

      room = Fabricate(:live_ephemeral_room, last_occupied_at: 31.minutes.ago)
      Live::ParticipantTracker.pin_transport!(room.id, "livekit")
      Live::ParticipantTracker.set_ingress(
        room.id,
        creator.id,
        ingress_id: "IN_ephemeral",
        user_id: creator.id,
        input_type: "WHIP_INPUT",
        mode: "whip_passthrough",
        created_at: Time.now.to_f,
        active: true,
      )

      delete_stub =
        stub_request(:post, "https://livekit.example.com/twirp/livekit.Ingress/DeleteIngress")
          .with(body: { ingressId: "IN_ephemeral" }.to_json)
          .to_return(status: 500, body: "boom")
          .then
          .to_return(status: 200, body: "{}")
      stub_request(
        :post,
        "https://livekit.example.com/twirp/livekit.RoomService/RemoveParticipant",
      ).to_return(status: 200, body: "{}")
      stub_request(
        :post,
        "https://livekit.example.com/twirp/livekit.RoomService/DeleteRoom",
      ).to_return(status: 200, body: "{}")

      described_class.destroy!(room)

      expect(delete_stub).to have_been_requested.once
      expect(Live::Room.exists?(room.id)).to eq(false)
      expect(
        Live::ParticipantTracker
          .pending_ingress_revocations(room.id)
          .map { |entry| entry[:ingress_id] },
      ).to eq(["IN_ephemeral"])
      expect(Live::ParticipantTracker.active_ingress_room_ids).to include(room.id)

      Live::IngressManager.reconcile_pending!

      expect(delete_stub).to have_been_requested.twice
      expect(Live::ParticipantTracker.pending_ingress_revocations(room.id)).to be_empty
      expect(Live::ParticipantTracker.active_ingress_room_ids).not_to include(room.id)
    ensure
      Live::ParticipantTracker.clear_ingresses(room.id) if room
    end
  end
end
