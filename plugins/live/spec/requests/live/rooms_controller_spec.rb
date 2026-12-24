# frozen_string_literal: true

require "rails_helper"

RSpec.describe Live::RoomsController do
  shared_context "with public and private rooms" do
    fab!(:staff, :admin)
    fab!(:user) { Fabricate(:user, trust_level: TrustLevel[2]) }
    fab!(:other_participant) { Fabricate(:user, trust_level: TrustLevel[2]) }
    fab!(:room) { Fabricate(:live_room, creator: staff, public: true) }
    fab!(:room_owner) { Fabricate(:user, trust_level: TrustLevel[2]) }
    fab!(:private_room_member) { Fabricate(:user, trust_level: TrustLevel[2]) }
    fab!(:private_room) { Fabricate(:live_room, creator: room_owner, public: false) }

    fab!(:private_room_membership) do
      private_room.room_memberships.create!(
        user: private_room_member,
        role: Live::RoomMembership::ROLE_PARTICIPANT,
      )
    end

    before do
      SiteSetting.live_enabled = true
      SiteSetting.live_allowed_groups =
        "#{Group::AUTO_GROUPS[:anonymous_users]}|#{Group::AUTO_GROUPS[:logged_in_users]}"
      SiteSetting.live_create_room_allowed_groups = "#{Group::AUTO_GROUPS[:trust_level_2]}"
    end

    # Presence plus the server-attested participant session that signal,
    # heartbeat, and state require. Returns the session id to send back.
    def establish_presence!(target_room, target_user)
      Live::ParticipantTracker.add(target_room.id, target_user.id)
      Live::ParticipantTracker.create_participant_session!(target_room.id, target_user.id)
    end
  end

  shared_context "with a chat channel linked to the room" do
    fab!(:channel) { Fabricate(:chat_channel, threading_enabled: true) }

    before do
      SiteSetting.chat_enabled = true
      SiteSetting.chat_allowed_groups =
        "#{Group::AUTO_GROUPS[:anonymous_users]}|#{Group::AUTO_GROUPS[:logged_in_users]}"
      room.update!(chat_channel_id: channel.id)
    end

    after do
      Live::ChatSession.clear(room.id)
      Live::ParticipantTracker.clear(room.id)
    end

    def join_room!(joining_user)
      Live::ParticipantTracker.add(room.id, joining_user.id)
    end
  end

  shared_context "with LiveKit support" do
    fab!(:user)
    fab!(:other_user, :user)
    fab!(:room) { Fabricate(:live_room, public: true) }

    before do
      SiteSetting.live_enabled = true
      SiteSetting.live_allowed_groups =
        "#{Group::AUTO_GROUPS[:anonymous_users]}|#{Group::AUTO_GROUPS[:logged_in_users]}"
    end

    after { Live::ParticipantTracker.clear(room.id) }

    def configure_livekit!
      SiteSetting.live_livekit_url = "wss://livekit.example.com"
      SiteSetting.live_livekit_api_key = "lk_api_key"
      SiteSetting.live_livekit_api_secret = "lk_api_secret"
      SiteSetting.live_livekit_room_policy = "all_rooms"
    end
  end

  shared_context "with a recordable LiveKit call" do
    fab!(:creator, :user)
    fab!(:participant, :user)
    fab!(:room) { Fabricate(:live_room, public: true, creator: creator) }

    before do
      SiteSetting.live_enabled = true
      SiteSetting.live_allowed_groups =
        "#{Group::AUTO_GROUPS[:anonymous_users]}|#{Group::AUTO_GROUPS[:logged_in_users]}"
      SiteSetting.live_livekit_url = "wss://livekit.example.com"
      SiteSetting.live_livekit_api_key = "lk_api_key"
      SiteSetting.live_livekit_api_secret = "lk_api_secret"
      SiteSetting.live_livekit_room_policy = "all_rooms"
      SiteSetting.live_livekit_recording_enabled = true
      Live::ParticipantTracker.pin_transport!(room.id, "livekit")
    end

    after { Live::ParticipantTracker.clear(room.id) }

    def stub_start(egress_id: "EG_1")
      stub_request(
        :post,
        "https://livekit.example.com/twirp/livekit.Egress/StartRoomCompositeEgress",
      ).to_return(body: { egressId: egress_id }.to_json)
    end

    def stub_stop
      stub_request(:post, "https://livekit.example.com/twirp/livekit.Egress/StopEgress").to_return(
        body: "{}",
      )
    end
  end

  shared_context "with an agent-enabled call" do
    fab!(:admin)
    fab!(:moderator)
    fab!(:user)
    fab!(:room) { Fabricate(:live_room, public: true) }

    before do
      SiteSetting.live_enabled = true
      SiteSetting.live_livekit_url = "wss://test.livekit.cloud"
      SiteSetting.live_livekit_api_key = "key"
      SiteSetting.live_livekit_api_secret = "secret"
      SiteSetting.live_livekit_agent_enabled = true
      Live::ParticipantTracker.pin_transport!(room.id, "livekit")
      Live::ParticipantTracker.add(room.id, user.id)
      @dispatch =
        stub_request(
          :post,
          "https://test.livekit.cloud/twirp/livekit.AgentDispatchService/CreateDispatch",
        ).to_return(status: 200, body: { id: "AD_test" }.to_json)
      stub_request(
        :post,
        "https://test.livekit.cloud/twirp/livekit.AgentDispatchService/DeleteDispatch",
      ).to_return(status: 200, body: "{}")
    end
  end

  shared_context "with a listener in a stage room" do
    fab!(:admin)
    fab!(:room_owner) { Fabricate(:user, trust_level: TrustLevel[2]) }
    fab!(:listener) { Fabricate(:user, trust_level: TrustLevel[2]) }
    fab!(:other_listener) { Fabricate(:user, trust_level: TrustLevel[2]) }
    fab!(:room) do
      Fabricate(
        :live_room,
        creator: room_owner,
        public: true,
        room_type: Live::Room::ROOM_TYPE_STAGE,
      )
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
  end

  shared_context "with a stage room that has a speaker and a moderator" do
    fab!(:staff, :admin)
    fab!(:room_owner) { Fabricate(:user, trust_level: TrustLevel[2]) }
    fab!(:listener) { Fabricate(:user, trust_level: TrustLevel[2]) }
    fab!(:other_listener) { Fabricate(:user, trust_level: TrustLevel[2]) }
    fab!(:room_speaker) { Fabricate(:user, trust_level: TrustLevel[2]) }
    fab!(:room_moderator) { Fabricate(:user, trust_level: TrustLevel[2]) }
    fab!(:room) { Fabricate(:live_room, creator: room_owner, public: true) }

    fab!(:speaker_membership) do
      room.room_memberships.create!(user: room_speaker, role: Live::RoomMembership::ROLE_SPEAKER)
    end

    fab!(:moderator_membership) do
      room.room_memberships.create!(
        user: room_moderator,
        role: Live::RoomMembership::ROLE_MODERATOR,
      )
    end

    before do
      SiteSetting.live_enabled = true
      SiteSetting.live_allowed_groups =
        "#{Group::AUTO_GROUPS[:anonymous_users]}|#{Group::AUTO_GROUPS[:logged_in_users]}"
      SiteSetting.live_create_room_allowed_groups = "#{Group::AUTO_GROUPS[:trust_level_2]}"
      room.update!(room_type: Live::Room::ROOM_TYPE_STAGE)
      Live::ParticipantTracker.add(room.id, listener.id)
      @listener_session_id =
        Live::ParticipantTracker.create_participant_session!(room.id, listener.id)
    end

    after { Live::ParticipantTracker.clear(room.id) }
  end

  describe "#index" do
    include_context "with public and private rooms"

    it "returns rooms visible to the user" do
      sign_in(user)

      get "/live/rooms.json"

      expect(response.status).to eq(200)
      expect(response.parsed_body["rooms"]).to be_present
    end

    it "returns message-bus positions for gap-free subscriptions" do
      sign_in(user)

      get "/live/rooms.json"

      expect(response.parsed_body["index_message_bus_last_id"]).to be_a(Integer)
      expect(response.parsed_body["rooms"].first["message_bus_last_id"]).to be_a(Integer)
    end

    it "returns preloaded participant and recording state" do
      sign_in(user)
      Live::ParticipantTracker.add(room.id, other_participant.id)
      Live::ParticipantTracker.update_metadata(room.id, other_participant.id, muted: true)
      Live::ParticipantTracker.set_recording(
        room.id,
        egress_id: "EG_1",
        user_id: staff.id,
        username: staff.username,
        started_at: 123.0,
      )

      get "/live/rooms.json"

      listed_room = response.parsed_body["rooms"].find { |candidate| candidate["id"] == room.id }
      expect(listed_room["active_participants"]).to contain_exactly(
        include("id" => other_participant.id, "muted" => true),
      )
      expect(listed_room["recording"]).to eq(
        "started_at" => 123.0,
        "started_by" => {
          "id" => staff.id,
          "username" => staff.username,
        },
      )
    ensure
      Live::ParticipantTracker.clear(room.id)
    end

    it "lists a member whose presence lapsed but whose session is resumable as reconnecting" do
      sign_in(user)
      Live::ParticipantTracker.add(room.id, other_participant.id)
      Live::ParticipantTracker.update_metadata(
        room.id,
        other_participant.id,
        { role: "participant" },
      )
      Live::ParticipantTracker.create_participant_session!(room.id, other_participant.id)
      Live::ParticipantTracker.pin_transport!(room.id, "mesh")
      Live::ParticipantTracker.expire_presence(room.id, other_participant.id)

      get "/live/rooms.json"

      listed_room = response.parsed_body["rooms"].find { |candidate| candidate["id"] == room.id }
      expect(listed_room["active_participants"]).to contain_exactly(
        include("id" => other_participant.id, "reconnecting" => true),
      )
    ensure
      Live::ParticipantTracker.clear(room.id)
    end

    it "does not add membership queries as the directory grows" do
      sign_in(user)
      get "/live/rooms.json"

      initial_queries =
        track_sql_queries { get "/live/rooms.json" }.grep(/live_room_memberships/).size

      4.times { Fabricate(:live_room, creator: Fabricate(:user), public: true) }
      expanded_queries =
        track_sql_queries { get "/live/rooms.json" }.grep(/live_room_memberships/).size

      expect(expanded_queries).to eq(initial_queries)
    end

    it "does not add chat channel queries as the directory grows" do
      SiteSetting.live_chat_enabled = true
      SiteSetting.chat_enabled = true
      room.update!(chat_channel_id: Fabricate(:chat_channel, threading_enabled: true).id)
      sign_in(staff)

      initial_queries =
        track_sql_queries { get "/live/rooms.json" }.grep(/FROM "chat_channels"/).size

      4.times do
        channel = Fabricate(:chat_channel, threading_enabled: true)
        Fabricate(:live_room, creator: Fabricate(:user), public: true, chat_channel_id: channel.id)
      end
      expanded_queries =
        track_sql_queries { get "/live/rooms.json" }.grep(/FROM "chat_channels"/).size

      expect(initial_queries).to eq(1)
      expect(expanded_queries).to eq(initial_queries)
    end

    it "hides non-public rooms from non-members who can create rooms" do
      sign_in(user)

      get "/live/rooms.json"

      expect(response.status).to eq(200)
      room_ids = response.parsed_body["rooms"].map { |listed_room| listed_room["id"] }
      expect(room_ids).not_to include(private_room.id)
      expect(response.parsed_body["can_create_room"]).to eq(true)
    end

    it "includes non-public rooms for their members" do
      sign_in(private_room_member)

      get "/live/rooms.json"

      room_ids = response.parsed_body["rooms"].map { |listed_room| listed_room["id"] }
      expect(room_ids).to include(room.id, private_room.id)
    end

    it "includes non-public rooms for site staff" do
      sign_in(staff)

      get "/live/rooms.json"

      room_ids = response.parsed_body["rooms"].map { |listed_room| listed_room["id"] }
      expect(room_ids).to include(private_room.id)
    end

    it "never lists ephemeral rooms, even to their members or staff" do
      ephemeral = Fabricate(:live_ephemeral_room, creator: staff, public: true)
      sign_in(staff)

      get "/live/rooms.json"

      room_ids = response.parsed_body["rooms"].map { |listed_room| listed_room["id"] }
      expect(room_ids).not_to include(ephemeral.id)
    end

    context "when anonymous" do
      it "returns only public rooms when access is open to everyone" do
        get "/live/rooms.json"

        expect(response.status).to eq(200)
        room_ids = response.parsed_body["rooms"].map { |r| r["id"] }
        expect(room_ids).to include(room.id)
        expect(room_ids).not_to include(private_room.id)
        expect(response.parsed_body["can_create_room"]).to eq(false)
      end

      it "returns no rooms when access is restricted to a group" do
        SiteSetting.live_allowed_groups = "#{Group::AUTO_GROUPS[:trust_level_2]}"

        get "/live/rooms.json"

        expect(response.status).to eq(200)
        expect(response.parsed_body["rooms"]).to be_empty
      end
    end
  end

  describe "#show" do
    context "with public and private rooms" do
      include_context "with public and private rooms"

      it "serves an ephemeral room directly, even though it is never listed" do
        ephemeral = Fabricate(:live_ephemeral_room, creator: staff, public: true)
        sign_in(user)

        get "/live/rooms/#{ephemeral.id}.json"

        expect(response.status).to eq(200)
        expect(response.parsed_body["room"]["ephemeral"]).to eq(true)
      end

      it "returns 403 for a non-member who can create rooms" do
        sign_in(user)

        get "/live/rooms/#{private_room.id}.json"

        expect(response.status).to eq(403)
      end

      it "returns the room to a member" do
        sign_in(private_room_member)

        get "/live/rooms/#{private_room.id}.json"

        expect(response.status).to eq(200)
        expect(response.parsed_body["room"]["id"]).to eq(private_room.id)
      end

      it "returns the room to site staff who aren't members" do
        sign_in(staff)

        get "/live/rooms/#{private_room.id}.json"

        expect(response.status).to eq(200)
      end

      it "returns 403 to anonymous visitors for non-public rooms" do
        get "/live/rooms/#{private_room.id}.json"

        expect(response.status).to eq(403)
      end

      it "marks a member whose presence lapsed but whose session is resumable as reconnecting" do
        Live::ParticipantTracker.add(room.id, user.id)
        Live::ParticipantTracker.add(room.id, other_participant.id)
        Live::ParticipantTracker.update_metadata(
          room.id,
          other_participant.id,
          { role: "participant" },
        )
        Live::ParticipantTracker.create_participant_session!(room.id, other_participant.id)
        Live::ParticipantTracker.pin_transport!(room.id, "mesh")
        Live::ParticipantTracker.expire_presence(room.id, other_participant.id)
        sign_in(user)

        get "/live/rooms/#{room.id}.json"

        expect(response.status).to eq(200)
        participants = response.parsed_body["room"]["active_participants"]
        expect(participants.map { |p| p["id"] }).to contain_exactly(user.id, other_participant.id)
        expect(participants.find { |p| p["id"] == other_participant.id }).to include(
          "reconnecting" => true,
        )
      end

      context "with a chat channel linked to the room" do
        include_context "with a chat channel linked to the room"

        describe "chat fields in the serialized room" do
          # Below the create-rooms group threshold, so not a manager of anything.
          fab!(:viewer) { Fabricate(:user, trust_level: TrustLevel[1]) }

          it "hides all chat fields from a signed-in non-participant" do
            sign_in(viewer)

            get "/live/rooms/#{room.id}.json"

            room_json = response.parsed_body["room"]
            expect(room_json.keys).not_to include(
              "chat_available",
              "chat_channel_id",
              "chat_idle_minutes",
            )
          end

          it "exposes availability — but not the settings — to a present participant" do
            sign_in(viewer)
            join_room!(viewer)

            get "/live/rooms/#{room.id}.json"

            room_json = response.parsed_body["room"]
            expect(room_json["chat_available"]).to eq(true)
            expect(room_json.keys).not_to include("chat_channel_id", "chat_idle_minutes")
          end

          it "exposes the chat settings to a manager" do
            sign_in(staff)

            get "/live/rooms/#{room.id}.json"

            room_json = response.parsed_body["room"]
            expect(room_json["chat_available"]).to eq(true)
            expect(room_json["chat_channel_id"]).to eq(channel.id)
            expect(room_json["chat_idle_minutes"]).to eq(15)
          end
        end
      end
    end

    context "with LiveKit support" do
      include_context "with LiveKit support"

      describe "per-room policy" do
        fab!(:managed_room) { Fabricate(:live_room, creator: user, public: true) }

        before do
          configure_livekit!
          SiteSetting.live_livekit_room_policy = "per_room"
        end

        after { Live::ParticipantTracker.clear(managed_room.id) }

        it "serializes the flag to managers only" do
          sign_in(user)
          get "/live/rooms/#{managed_room.id}.json"
          expect(response.parsed_body["room"]).to have_key("livekit_enabled")

          sign_in(other_user)
          get "/live/rooms/#{managed_room.id}.json"
          expect(response.parsed_body["room"]).not_to have_key("livekit_enabled")
        end
      end

      describe "expected_transport in the serialized room" do
        before { sign_in(user) }

        it "predicts mesh when livekit is unconfigured" do
          get "/live/rooms/#{room.id}.json"

          expect(response.parsed_body["room"]["expected_transport"]).to eq("mesh")
        end

        it "predicts livekit when configured and allowed for the room" do
          configure_livekit!

          get "/live/rooms/#{room.id}.json"

          expect(response.parsed_body["room"]["expected_transport"]).to eq("livekit")
        end

        it "reports the pinned transport of a live call over the current resolution" do
          post "/live/rooms/#{room.id}/join.json"
          expect(response.parsed_body["transport"]).to eq("mesh")

          configure_livekit!

          get "/live/rooms/#{room.id}.json"

          expect(response.parsed_body["room"]["expected_transport"]).to eq("mesh")
        end
      end
    end

    context "with a recordable LiveKit call" do
      include_context "with a recordable LiveKit call"

      it "serializes an active recording for any viewer" do
        sign_in(creator)
        stub_start
        post "/live/rooms/#{room.id}/recording.json"

        sign_in(participant)
        get "/live/rooms/#{room.id}.json"

        expect(response.status).to eq(200)
        expect(response.parsed_body["room"]["recording"]["started_by"]["username"]).to eq(
          creator.username,
        )
      end

      it "omits the recording field when nothing is being recorded" do
        sign_in(participant)

        get "/live/rooms/#{room.id}.json"

        expect(response.status).to eq(200)
        expect(response.parsed_body["room"]).not_to have_key("recording")
      end
    end
  end

  describe "#create" do
    context "with public and private rooms" do
      include_context "with public and private rooms"

      it "allows trusted user to create a room" do
        sign_in(user)

        post "/live/rooms.json", params: { room: { name: "Game Night", public: true } }

        expect(response.status).to eq(200)
        expect(response.parsed_body["room"]["name"]).to eq("Game Night")
      end

      it "accepts an optional slug and generates one when it is blank" do
        sign_in(user)

        post "/live/rooms.json",
             params: {
               room: {
                 name: "Game Night",
                 slug: "Friday Hangout",
                 public: true,
               },
             }
        expect(response.status).to eq(200)
        expect(response.parsed_body["room"]["slug"]).to eq("friday-hangout")

        post "/live/rooms.json", params: { room: { name: "Movie Night", slug: "", public: true } }
        expect(response.status).to eq(200)
        expect(response.parsed_body["room"]["slug"]).to eq("movie-night")
      end

      it "does not count ephemeral rooms against the per-user room limit" do
        SiteSetting.live_max_rooms_per_user = 1
        Fabricate(:live_ephemeral_room, creator: user)
        sign_in(user)

        post "/live/rooms.json", params: { room: { name: "Game Night", public: true } }

        expect(response.status).to eq(200)
      end

      it "denies room creation to users outside the create-room groups" do
        low_trust_user = Fabricate(:user, trust_level: TrustLevel[0])
        sign_in(low_trust_user)

        post "/live/rooms.json", params: { room: { name: "Game Night", public: true } }

        expect(response.status).to eq(403)
      end
    end

    context "with LiveKit support" do
      include_context "with LiveKit support"

      describe "per-room policy" do
        fab!(:managed_room) { Fabricate(:live_room, creator: user, public: true) }

        before do
          configure_livekit!
          SiteSetting.live_livekit_room_policy = "per_room"
        end

        after { Live::ParticipantTracker.clear(managed_room.id) }

        it "accepts livekit_enabled" do
          SiteSetting.live_create_room_allowed_groups = "#{Group::AUTO_GROUPS[:trust_level_2]}"
          sign_in(Fabricate(:user, trust_level: TrustLevel[2]))

          post "/live/rooms.json",
               params: {
                 room: {
                   name: "Town hall",
                   public: true,
                   livekit_enabled: true,
                 },
               }

          expect(response.status).to eq(200)
          expect(Live::Room.find_by(name: "Town hall").livekit_enabled).to eq(true)
        end
      end
    end
  end

  describe "#join" do
    context "with public and private rooms" do
      include_context "with public and private rooms"

      it "returns a participant session id and rotates it on rejoin" do
        sign_in(user)

        post "/live/rooms/#{room.id}/join.json"
        first_session_id = response.parsed_body["participant_session_id"]

        expect(first_session_id).to be_present
        expect(
          Live::ParticipantTracker.valid_participant_session?(room.id, user.id, first_session_id),
        ).to eq(true)

        post "/live/rooms/#{room.id}/join.json"
        second_session_id = response.parsed_body["participant_session_id"]

        expect(second_session_id).to be_present
        expect(second_session_id).not_to eq(first_session_id)
        expect(
          Live::ParticipantTracker.valid_participant_session?(room.id, user.id, first_session_id),
        ).to eq(false)
      end

      it "treats a repeated join carrying the live session as idempotent" do
        sign_in(user)

        post "/live/rooms/#{room.id}/join.json"
        session_id = response.parsed_body["participant_session_id"]
        expect(Live::Session.where(user: user, room: room).count).to eq(1)

        messages =
          MessageBus.track_publish(Live.room_channel(room.id)) do
            post "/live/rooms/#{room.id}/join.json", params: { participant_session_id: session_id }
          end

        expect(response.status).to eq(200)
        expect(response.parsed_body["participant_session_id"]).to eq(session_id)
        expect(
          Live::ParticipantTracker.valid_participant_session?(room.id, user.id, session_id),
        ).to eq(true)
        expect(Live::Session.where(user: user, room: room).count).to eq(1)
        expect(messages.select { |message| message.data[:type] == "participants" }).to be_empty
      end

      it "reuses the open analytics session and skips join side effects for a present user omitting the session id" do
        SiteSetting.live_analytics_enabled = true
        sign_in(user)

        post "/live/rooms/#{room.id}/join.json"
        first_session_id = response.parsed_body["participant_session_id"]
        analytics_id = Live::Session.find_by(user: user, room: room).id

        messages =
          MessageBus.track_publish(Live.room_channel(room.id)) do
            5.times { post "/live/rooms/#{room.id}/join.json" }
          end

        expect(response.status).to eq(200)
        # The takeover still rotates the participant session so the newest tab
        # holds signaling authority...
        expect(response.parsed_body["participant_session_id"]).not_to eq(first_session_id)
        # ...but replayed joins are not an analytics-row or broadcast factory.
        sessions = Live::Session.where(user: user, room: room)
        expect(sessions.count).to eq(1)
        expect(sessions.first.id).to eq(analytics_id)
        expect(sessions.first.left_at).to be_nil
        expect(messages.select { |message| message.data[:type] == "participants" }).to be_empty
      end

      it "mints a fresh session and analytics session on a genuine rejoin after leave" do
        sign_in(user)

        post "/live/rooms/#{room.id}/join.json"
        first_session_id = response.parsed_body["participant_session_id"]

        delete "/live/rooms/#{room.id}/leave.json",
               params: {
                 participant_session_id: first_session_id,
               }

        post "/live/rooms/#{room.id}/join.json",
             params: {
               participant_session_id: first_session_id,
             }

        expect(response.status).to eq(200)
        expect(response.parsed_body["participant_session_id"]).not_to eq(first_session_id)
        expect(Live::Session.where(user: user, room: room).count).to eq(2)
      end

      it "returns 422 when the room is at its own participant limit" do
        room.update!(max_participants: 2)
        establish_presence!(room, staff)
        establish_presence!(room, other_participant)
        sign_in(user)

        post "/live/rooms/#{room.id}/join.json"

        expect(response.status).to eq(422)
        expect(response.parsed_body["errors"]).to include(I18n.t("live.errors.room_full"))
        expect(Live::ParticipantTracker.user_ids(room.id)).not_to include(user.id)
      end

      it "returns 422 when the room is at the site-wide participant ceiling" do
        SiteSetting.live_max_room_participants = 2
        establish_presence!(room, staff)
        establish_presence!(room, other_participant)
        sign_in(user)

        post "/live/rooms/#{room.id}/join.json"

        expect(response.status).to eq(422)
      end

      it "lets an existing participant rejoin a full room" do
        room.update!(max_participants: 2)
        establish_presence!(room, staff)
        establish_presence!(room, user)
        sign_in(user)

        post "/live/rooms/#{room.id}/join.json"

        expect(response.status).to eq(200)
        expect(Live::ParticipantTracker.user_ids(room.id)).to include(user.id)
      end

      it "frees the slots of participants whose presence expired" do
        room.update!(max_participants: 2)
        establish_presence!(room, staff)
        establish_presence!(room, other_participant)
        key = "#{Live::ParticipantTracker::KEY_NAMESPACE}:#{room.id}:participants"
        Discourse.redis.zadd(key, 1.hour.ago.to_f, staff.id)
        sign_in(user)

        post "/live/rooms/#{room.id}/join.json"

        expect(response.status).to eq(200)
        expect(Live::ParticipantTracker.user_ids(room.id)).to contain_exactly(
          other_participant.id,
          user.id,
        )
      end

      it "returns 403 when a non-member who can create rooms joins a private room" do
        sign_in(user)

        post "/live/rooms/#{private_room.id}/join.json"

        expect(response.status).to eq(403)
        expect(Live::ParticipantTracker.user_ids(private_room.id)).not_to include(user.id)
      end

      it "lets a member join a private room" do
        sign_in(private_room_member)

        post "/live/rooms/#{private_room.id}/join.json"

        expect(response.status).to eq(200)
        expect(Live::ParticipantTracker.user_ids(private_room.id)).to include(
          private_room_member.id,
        )
      end

      it "lets site staff join a private room they aren't a member of" do
        sign_in(staff)

        post "/live/rooms/#{private_room.id}/join.json"

        expect(response.status).to eq(200)
      end

      it "redeems a pending invite when joining with the inviter's username" do
        invite =
          Live::Invite.create!(
            room_id: room.id,
            user_id: user.id,
            invited_by_id: other_participant.id,
            source: Live::Invite::SOURCES[:notification],
          )
        sign_in(user)

        post "/live/rooms/#{room.id}/join.json", params: { invited_by: other_participant.username }

        expect(response.status).to eq(200)
        expect(invite.reload.redeemed_at).to be_present
      end

      it "marks the room's unread invitation notifications read on join, leaving other rooms' alone" do
        Live::RoomInviter.invite!(room: room, inviter: other_participant, users: [user])
        Live::RoomInviter.invite!(room: private_room, inviter: room_owner, users: [user])
        invitation_notifications =
          user.notifications.where(notification_type: Notification.types[:live_invitation])
        room_notification =
          invitation_notifications.find do |notification|
            notification.data_hash[:room_id] == room.id
          end
        other_room_notification =
          invitation_notifications.find do |notification|
            notification.data_hash[:room_id] == private_room.id
          end
        sign_in(user)

        post "/live/rooms/#{room.id}/join.json"

        expect(response.status).to eq(200)
        expect(room_notification.reload.read).to eq(true)
        expect(other_room_notification.reload.read).to eq(false)
      end

      it "records a link invite when joining through a shared invite URL, only once" do
        sign_in(user)

        2.times do
          post "/live/rooms/#{room.id}/join.json",
               params: {
                 invited_by: other_participant.username,
               }
          delete "/live/rooms/#{room.id}/leave.json"
        end

        invites = Live::Invite.where(room_id: room.id, user_id: user.id)
        expect(invites.count).to eq(1)
        expect(invites.first.source).to eq(Live::Invite::SOURCES[:link])
        expect(invites.first.invited_by_id).to eq(other_participant.id)
        expect(invites.first.redeemed_at).to be_present
      end

      it "does not let users credit themselves through their own invite link" do
        sign_in(user)

        post "/live/rooms/#{room.id}/join.json", params: { invited_by: user.username }

        expect(response.status).to eq(200)
        expect(Live::Invite.count).to eq(0)
      end

      it "returns the ICE configuration with per-user TURN credentials" do
        SiteSetting.live_stun_servers = ""
        SiteSetting.live_turn_secret = "coturn-shared-secret"
        SiteSetting.live_turn_secret_servers = "turn:turn.example.com:3478"
        sign_in(user)

        post "/live/rooms/#{room.id}/join.json"

        expect(response.status).to eq(200)

        ice = response.parsed_body["ice"]
        turn_server = ice["servers"].first
        expiry, site, credential_user_id = turn_server["username"].split(":")

        expect(credential_user_id).to eq(user.id.to_s)
        expect(site).to eq(Discourse.current_hostname)
        expect(expiry.to_i).to be > Time.zone.now.to_i
        expect(turn_server["credential"]).to eq(
          Base64.strict_encode64(
            OpenSSL::HMAC.digest("SHA1", "coturn-shared-secret", turn_server["username"]),
          ),
        )
        expect(ice["transport_policy"]).to eq("all")
      end

      it "tracks users when they join a room" do
        sign_in(user)

        post "/live/rooms/#{room.id}/join.json"

        expect(response.status).to eq(200)
        json = response.parsed_body
        expect(json["room"]["active_participants"].map { |p| p["id"] }).to include(user.id)
      end

      it "broadcasts participants to the allowed groups, anonymous subscribers included" do
        sign_in(user)
        Live::ParticipantTracker.add(room.id, other_participant.id)

        messages =
          MessageBus.track_publish(Live.room_channel(room.id)) do
            post "/live/rooms/#{room.id}/join.json"
          end

        expect(response.status).to eq(200)

        participants_message = messages.find { |message| message.data[:type] == "participants" }
        expect(participants_message).to be_present
        expect(participants_message.group_ids).to include(
          Group::AUTO_GROUPS[:anonymous_users],
          Group::AUTO_GROUPS[:logged_in_users],
        )
      end

      context "with user status integration" do
        before do
          SiteSetting.enable_user_status = true
          SiteSetting.live_auto_status_enabled = true
        end

        it "sets user status on join" do
          sign_in(user)

          post "/live/rooms/#{room.id}/join.json"

          user.reload
          expect(user.user_status.emoji).to eq("studio_microphone")
          expect(user.user_status.description).to eq("In #{room.name}")
        end

        it "skips status when user already has one" do
          sign_in(user)
          user.set_status!("Busy", "no_entry")

          post "/live/rooms/#{room.id}/join.json"

          user.reload
          expect(user.user_status.emoji).to eq("no_entry")
        end

        it "skips status when skip_status param is sent" do
          sign_in(user)

          post "/live/rooms/#{room.id}/join.json", params: { skip_status: true }

          user.reload
          expect(user.user_status).to be_nil
        end

        it "hides the public room name when live_allowed_groups excludes anonymous users on a public site" do
          SiteSetting.login_required = false
          SiteSetting.live_allowed_groups = Group::AUTO_GROUPS[:logged_in_users].to_s
          sign_in(user)

          post "/live/rooms/#{room.id}/join.json"

          user.reload
          expect(user.user_status.emoji).to eq("studio_microphone")
          expect(user.user_status.description).to eq("In a live room")
          expect(user.user_status.description).not_to include(room.name)
        end
      end

      it "returns the signal channel position to resume from" do
        sign_in(user)
        MessageBus.publish(Live.room_signal_channel(room.id), { type: "signal" })

        post "/live/rooms/#{room.id}/join.json"

        expect(response.status).to eq(200)
        expect(response.parsed_body["signal_message_bus_last_id"]).to eq(
          MessageBus.last_id(Live.room_signal_channel(room.id)),
        )
      end

      context "with metadata" do
        it "includes is_muted and is_deafened in active_participants when metadata exists" do
          sign_in(user)
          Live::ParticipantTracker.add(room.id, other_participant.id)
          Live::ParticipantTracker.update_metadata(
            room.id,
            other_participant.id,
            { is_muted: true, is_deafened: true },
          )

          post "/live/rooms/#{room.id}/join.json"

          expect(response.status).to eq(200)
          participants = response.parsed_body["room"]["active_participants"]
          participant = participants.find { |p| p["id"] == other_participant.id }
          expect(participant["is_muted"]).to eq(true)
          expect(participant["is_deafened"]).to eq(true)
        end
      end
    end

    context "with LiveKit support" do
      include_context "with LiveKit support"

      context "when signed in" do
        before { sign_in(user) }

        it "resolves to mesh with no livekit payload when unconfigured" do
          post "/live/rooms/#{room.id}/join.json"

          expect(response.status).to eq(200)
          expect(response.parsed_body.keys).to contain_exactly(
            "transport",
            "participant_session_id",
            "signal_message_bus_last_id",
            "ice",
            "room",
          )
          expect(response.parsed_body["transport"]).to eq("mesh")
        end

        it "resolves to livekit with a url and a decodable token when configured" do
          configure_livekit!

          post "/live/rooms/#{room.id}/join.json"

          expect(response.status).to eq(200)
          expect(response.parsed_body["transport"]).to eq("livekit")
          expect(response.parsed_body["livekit"]["url"]).to eq("wss://livekit.example.com")

          payload =
            JWT.decode(
              response.parsed_body["livekit"]["token"],
              SiteSetting.live_livekit_api_secret,
              true,
              algorithm: "HS256",
            ).first
          expect(payload["sub"]).to eq(user.id.to_s)
          expect(payload["video"]["room"]).to eq(Live::Livekit.room_name(room))
        end

        it "never leaks the api secret in the response" do
          configure_livekit!

          post "/live/rooms/#{room.id}/join.json"

          expect(response.body).not_to include(SiteSetting.live_livekit_api_secret)
        end

        it "holds the pinned transport across a config change" do
          configure_livekit!
          post "/live/rooms/#{room.id}/join.json"
          expect(response.parsed_body["transport"]).to eq("livekit")

          SiteSetting.live_livekit_room_policy = "disabled"

          sign_in(other_user)
          post "/live/rooms/#{room.id}/join.json"

          expect(response.parsed_body["transport"]).to eq("livekit")
          expect(response.parsed_body["livekit"]["token"]).to be_present
        end

        it "re-resolves the transport once the room has emptied" do
          configure_livekit!
          post "/live/rooms/#{room.id}/join.json"
          expect(response.parsed_body["transport"]).to eq("livekit")

          SiteSetting.live_livekit_room_policy = "disabled"
          # The last leave also deletes the now-empty room from the SFU.
          stub_request(:post, "https://livekit.example.com/twirp/livekit.RoomService/DeleteRoom")
          delete "/live/rooms/#{room.id}/leave.json"
          expect(Live::ParticipantTracker.pinned_transport(room.id)).to be_nil

          post "/live/rooms/#{room.id}/join.json"

          expect(response.parsed_body["transport"]).to eq("mesh")
        end

        it "fails the join with a 503 when the token cannot be minted" do
          configure_livekit!
          Live::Livekit.stubs(:mint_token).raises(Live::Livekit::MintError.new("boom"))

          post "/live/rooms/#{room.id}/join.json"

          expect(response.status).to eq(503)
          expect(response.parsed_body["errors"]).to include(
            I18n.t("live.errors.livekit_unavailable"),
          )
          expect(Live::ParticipantTracker.user_ids(room.id)).to be_empty
        end

        it "falls back to mesh on mint failure only when opted in and the room is empty" do
          configure_livekit!
          SiteSetting.live_livekit_mesh_fallback = true
          Live::Livekit.stubs(:mint_token).raises(Live::Livekit::MintError.new("boom"))

          post "/live/rooms/#{room.id}/join.json"

          expect(response.status).to eq(200)
          expect(response.parsed_body["transport"]).to eq("mesh")
          expect(Live::ParticipantTracker.pinned_transport(room.id)).to eq("mesh")
        end

        it "never falls back on mint failure while the room is occupied on livekit" do
          configure_livekit!
          SiteSetting.live_livekit_mesh_fallback = true
          Live::ParticipantTracker.pin_transport!(room.id, "livekit")
          Live::ParticipantTracker.add(room.id, other_user.id)
          Live::Livekit.stubs(:mint_token).raises(Live::Livekit::MintError.new("boom"))

          post "/live/rooms/#{room.id}/join.json"

          expect(response.status).to eq(503)
          expect(Live::ParticipantTracker.pinned_transport(room.id)).to eq("livekit")
        end

        it "cleans up an agent-only call before falling back to mesh" do
          configure_livekit!
          SiteSetting.live_livekit_mesh_fallback = true
          bot_id = Fabricate(:user, id: -1400).id
          Live::ParticipantTracker.pin_transport!(room.id, "livekit")
          Live::ParticipantTracker.add(room.id, bot_id)
          Live::Livekit.stubs(:mint_token).raises(Live::Livekit::MintError.new("boom"))
          Live::Livekit::RoomServiceClient.expects(:remove_participant).with(room, bot_id)
          Live::Livekit::RoomServiceClient.expects(:delete_room).with(room)

          post "/live/rooms/#{room.id}/join.json"

          expect(response.status).to eq(200)
          expect(response.parsed_body["transport"]).to eq("mesh")
          expect(Live::ParticipantTracker.user_ids(room.id)).to contain_exactly(user.id)
          expect(Live::ParticipantTracker.pinned_transport(room.id)).to eq("mesh")
        end

        it "fails a livekit-pinned join when the config was half-deleted" do
          configure_livekit!
          Live::ParticipantTracker.pin_transport!(room.id, "livekit")
          Live::ParticipantTracker.add(room.id, other_user.id)
          SiteSetting.live_livekit_api_secret = ""

          post "/live/rooms/#{room.id}/join.json"

          expect(response.status).to eq(503)
        end
      end

      describe "per-room policy" do
        fab!(:managed_room) { Fabricate(:live_room, creator: user, public: true) }

        before do
          configure_livekit!
          SiteSetting.live_livekit_room_policy = "per_room"
        end

        after { Live::ParticipantTracker.clear(managed_room.id) }

        before { sign_in(user) }

        it "resolves the transport from the room's flag" do
          post "/live/rooms/#{room.id}/join.json"
          expect(response.parsed_body["transport"]).to eq("mesh")

          managed_room.update!(livekit_enabled: true)
          post "/live/rooms/#{managed_room.id}/join.json"
          expect(response.parsed_body["transport"]).to eq("livekit")
        end

        it "keeps a live livekit call on livekit when the flag is disabled mid-call" do
          managed_room.update!(livekit_enabled: true)
          post "/live/rooms/#{managed_room.id}/join.json"
          expect(response.parsed_body["transport"]).to eq("livekit")

          managed_room.update!(livekit_enabled: false)

          sign_in(other_user)
          post "/live/rooms/#{managed_room.id}/join.json"
          expect(response.parsed_body["transport"]).to eq("livekit")
        end

        it "keeps a live mesh call on mesh when the flag is enabled mid-call" do
          post "/live/rooms/#{managed_room.id}/join.json"
          expect(response.parsed_body["transport"]).to eq("mesh")

          managed_room.update!(livekit_enabled: true)

          sign_in(other_user)
          post "/live/rooms/#{managed_room.id}/join.json"
          expect(response.parsed_body["transport"]).to eq("mesh")
          expect(response.parsed_body["livekit"]).to be_nil
        end
      end
    end

    context "with a listener in a stage room" do
      include_context "with a listener in a stage room"

      context "when an invited listener's presence has lapsed" do
        before do
          Live::ParticipantTracker.set_speak_invitation(room.id, listener.id, inviter: room_owner)
          Live::ParticipantTracker.expire_presence(room.id, listener.id)
          sign_in(listener)
        end

        it "drops the invitation when the listener joins again" do
          post "/live/rooms/#{room.id}/join.json",
               params: {
                 participant_session_id: @listener_session_id,
               }

          expect(response.status).to eq(200)
          expect(Live::ParticipantTracker.user_ids(room.id)).to include(listener.id)
          expect(Live::ParticipantTracker.speak_invitation(room.id, listener.id)).to be_nil
        end
      end

      it "assigns moderator metadata to a site admin joining a stage room without a membership" do
        sign_in(admin)

        post "/live/rooms/#{room.id}/join.json"

        expect(response.status).to eq(200)
        expect(Live::ParticipantTracker.get_metadata(room.id, admin.id)[:role]).to eq("moderator")
      end

      it "marks a joining stage listener as muted in metadata" do
        sign_in(other_listener)

        post "/live/rooms/#{room.id}/join.json"

        expect(response.status).to eq(200)
        metadata = Live::ParticipantTracker.get_metadata(room.id, other_listener.id)
        expect(metadata[:role]).to eq("participant")
        expect(metadata[:is_muted]).to eq(true)
      end
    end
  end

  describe "#leave" do
    context "with public and private rooms" do
      include_context "with public and private rooms"

      before do
        SiteSetting.enable_user_status = true
        SiteSetting.live_auto_status_enabled = true
      end

      it "clears Live status on leave" do
        sign_in(user)
        Live::ParticipantTracker.add(room.id, user.id)
        user.set_status!("In #{room.name}", "studio_microphone", 2.minutes.from_now)

        delete "/live/rooms/#{room.id}/leave.json"

        expect(response.status).to eq(204)
        user.reload
        expect(user.user_status).to be_nil
      end

      it "preserves non-Live status on leave" do
        sign_in(user)
        Live::ParticipantTracker.add(room.id, user.id)
        user.set_status!("On vacation", "palm_tree")

        delete "/live/rooms/#{room.id}/leave.json"

        expect(response.status).to eq(204)
        user.reload
        expect(user.user_status.emoji).to eq("palm_tree")
      end

      it "keeps the user out when a racing heartbeat lands after the leave" do
        sign_in(user)
        Live::ParticipantTracker.add(room.id, user.id)

        delete "/live/rooms/#{room.id}/leave.json"
        post "/live/rooms/#{room.id}/heartbeat.json"

        expect(response.status).to eq(204)
        expect(Live::ParticipantTracker.user_ids(room.id)).not_to include(user.id)
      end

      it "lets the user rejoin immediately after leaving" do
        sign_in(user)
        Live::ParticipantTracker.add(room.id, user.id)

        delete "/live/rooms/#{room.id}/leave.json"
        post "/live/rooms/#{room.id}/join.json"

        expect(response.status).to eq(200)
        expect(Live::ParticipantTracker.user_ids(room.id)).to include(user.id)
      end

      it "ignores a leave carrying a session that a newer join superseded" do
        sign_in(user)

        post "/live/rooms/#{room.id}/join.json"
        stale_session_id = response.parsed_body["participant_session_id"]

        post "/live/rooms/#{room.id}/join.json"
        current_session_id = response.parsed_body["participant_session_id"]

        delete "/live/rooms/#{room.id}/leave.json",
               params: {
                 participant_session_id: stale_session_id,
               }

        expect(response.status).to eq(204)
        expect(Live::ParticipantTracker.user_ids(room.id)).to include(user.id)
        expect(
          Live::ParticipantTracker.valid_participant_session?(room.id, user.id, current_session_id),
        ).to eq(true)
      end

      it "removes presence when the leave carries the current session" do
        sign_in(user)

        post "/live/rooms/#{room.id}/join.json"
        session_id = response.parsed_body["participant_session_id"]

        delete "/live/rooms/#{room.id}/leave.json", params: { participant_session_id: session_id }

        expect(response.status).to eq(204)
        expect(Live::ParticipantTracker.user_ids(room.id)).not_to include(user.id)
        expect(Live::ParticipantTracker.participant_session?(room.id, user.id)).to eq(false)
      end
    end

    context "with LiveKit support" do
      include_context "with LiveKit support"

      before do
        configure_livekit!
        sign_in(user)
      end

      it "deletes the SFU room when the last participant leaves" do
        post "/live/rooms/#{room.id}/join.json"
        expect(response.parsed_body["transport"]).to eq("livekit")
        stub =
          stub_request(
            :post,
            "https://livekit.example.com/twirp/livekit.RoomService/DeleteRoom",
          ).with(body: { room: Live::Livekit.room_name(room) }.to_json)

        delete "/live/rooms/#{room.id}/leave.json"

        expect(response.status).to eq(204)
        expect(stub).to have_been_requested
        expect(Live::ParticipantTracker.pinned_transport(room.id)).to be_nil
      end

      it "keeps the SFU room while other participants remain" do
        Live::ParticipantTracker.pin_transport!(room.id, "livekit")
        Live::ParticipantTracker.add(room.id, other_user.id)
        post "/live/rooms/#{room.id}/join.json"
        stub = stub_request(:post, %r{\Ahttps://livekit\.example\.com/twirp/})

        delete "/live/rooms/#{room.id}/leave.json"

        expect(response.status).to eq(204)
        expect(stub).not_to have_been_requested
        expect(Live::ParticipantTracker.pinned_transport(room.id)).to eq("livekit")
      end
    end

    context "with a listener in a stage room" do
      include_context "with a listener in a stage room"

      it "ends session-only speaker grants when the last participant leaves" do
        Live::StageRoles.grant_session_speaker!(room, listener)
        sign_in(listener)

        delete "/live/rooms/#{room.id}/leave.json",
               params: {
                 participant_session_id: @listener_session_id,
               }

        expect(response.status).to eq(204)
        expect(Live::ParticipantTracker.session_speaker?(room.id, listener.id)).to eq(false)
      end
    end
  end

  describe "#heartbeat" do
    context "with public and private rooms" do
      include_context "with public and private rooms"

      it "refreshes lapsed presence when the participant session is still valid" do
        sign_in(user)
        session_id = establish_presence!(room, user)

        # The heartbeat lapsed (laptop asleep) but the session TTL has not.
        key = "#{Live::ParticipantTracker::KEY_NAMESPACE}:#{room.id}:participants"
        Discourse.redis.zadd(key, 1.hour.ago.to_f, user.id)

        post "/live/rooms/#{room.id}/heartbeat.json", params: { participant_session_id: session_id }

        expect(response.status).to eq(204)
        expect(Live::ParticipantTracker.user_ids(room.id)).to include(user.id)
      end

      it "returns 410 and revokes the session when the room filled up while presence was lapsed" do
        room.update!(max_participants: 2)
        sign_in(user)
        session_id = establish_presence!(room, user)
        key = "#{Live::ParticipantTracker::KEY_NAMESPACE}:#{room.id}:participants"
        Discourse.redis.zadd(key, 1.hour.ago.to_f, user.id)
        establish_presence!(room, staff)
        establish_presence!(room, other_participant)

        post "/live/rooms/#{room.id}/heartbeat.json", params: { participant_session_id: session_id }

        expect(response.status).to eq(410)
        expect(Live::ParticipantTracker.user_ids(room.id)).not_to include(user.id)
        expect(Live::ParticipantTracker.participant_session?(room.id, user.id)).to eq(false)
      end

      it "keeps lapsed members with a resumable session on the roster so peers keep their media" do
        sign_in(user)
        Live::ParticipantTracker.pin_transport!(room.id, "mesh")
        session_id = establish_presence!(room, user)
        establish_presence!(room, other_participant)
        Live::ParticipantTracker.update_metadata(
          room.id,
          other_participant.id,
          { role: "participant" },
        )
        key = "#{Live::ParticipantTracker::KEY_NAMESPACE}:#{room.id}:participants"
        Discourse.redis.zadd(key, 1.hour.ago.to_f, other_participant.id)

        published = []
        allow(MessageBus).to receive(:publish) { |channel, data, _opts| published << data }

        post "/live/rooms/#{room.id}/heartbeat.json", params: { participant_session_id: session_id }

        expect(response.status).to eq(204)
        participants_message = published.find { |data| data[:type] == "participants" }
        expect(participants_message[:participants].map { |p| p[:id] }).to contain_exactly(
          user.id,
          other_participant.id,
        )
        reconnecting =
          participants_message[:participants].find { |p| p[:id] == other_participant.id }
        expect(reconnecting[:reconnecting]).to eq(true)
        expect(participants_message[:participants].find { |p| p[:id] == user.id }).not_to have_key(
          :reconnecting,
        )
        expect(participants_message[:resuming_ids]).to contain_exactly(other_participant.id)
      end

      it "rejects a heartbeat without a participant session and creates no presence" do
        sign_in(user)

        post "/live/rooms/#{room.id}/heartbeat.json"

        expect(response.status).to eq(403)
        expect(Live::ParticipantTracker.user_ids(room.id)).not_to include(user.id)
      end

      it "broadcasts the participant list when a stale participant has dropped out" do
        sign_in(user)
        session_id = establish_presence!(room, user)
        Live::ParticipantTracker.add(room.id, other_participant.id)

        # other_participant left abruptly (refresh/close) and their heartbeat lapsed.
        key = "#{Live::ParticipantTracker::KEY_NAMESPACE}:#{room.id}:participants"
        Discourse.redis.zadd(key, 1.hour.ago.to_f, other_participant.id)

        published = []
        allow(MessageBus).to receive(:publish) { |channel, data, _opts| published << data }

        post "/live/rooms/#{room.id}/heartbeat.json", params: { participant_session_id: session_id }

        expect(response.status).to eq(204)
        participants_message = published.find { |data| data[:type] == "participants" }
        expect(participants_message).to be_present
        expect(participants_message[:participants].map { |p| p[:id] }).to contain_exactly(user.id)
      end

      it "does not broadcast when membership and state are unchanged" do
        sign_in(user)
        session_id = establish_presence!(room, user)
        # Prime the stored fingerprint so the next heartbeat sees no change.
        Live::RoomBroadcaster.publish_participants_if_changed(room)

        published = []
        allow(MessageBus).to receive(:publish) { |channel, data, _opts| published << data }

        post "/live/rooms/#{room.id}/heartbeat.json", params: { participant_session_id: session_id }

        expect(response.status).to eq(204)
        expect(published.find { |data| data[:type] == "participants" }).to be_nil
      end

      context "with user status integration" do
        before do
          SiteSetting.enable_user_status = true
          SiteSetting.live_auto_status_enabled = true
          sign_in(user)
          @participant_session_id = establish_presence!(room, user)
          Live::ParticipantTracker.update_metadata(room.id, user.id, { role: "participant" })
          Live::UserStatusManager.set_live_status(user, room)
        end

        it "keeps the status without an expiry across heartbeats" do
          post "/live/rooms/#{room.id}/heartbeat.json",
               params: {
                 participant_session_id: @participant_session_id,
               }

          user.reload
          expect(user.user_status.emoji).to eq("studio_microphone")
          expect(user.user_status.ends_at).to be_nil
        end

        it "does not republish an unchanged status on heartbeat" do
          messages =
            MessageBus.track_publish do
              post "/live/rooms/#{room.id}/heartbeat.json",
                   params: {
                     participant_session_id: @participant_session_id,
                   }
            end

          expect(messages.select { |m| m.channel.include?("user-status") }).to be_empty
        end

        it "transitions to AFK status" do
          post "/live/rooms/#{room.id}/heartbeat.json",
               params: {
                 idle_state: "afk",
                 participant_session_id: @participant_session_id,
               }

          user.reload
          expect(user.user_status.emoji).to eq("zzz")
          expect(user.user_status.description).to eq("AFK in #{room.name}")
        end

        it "transitions back from AFK to active status" do
          Live::UserStatusManager.set_afk_status(user, room)

          post "/live/rooms/#{room.id}/heartbeat.json",
               params: {
                 idle_state: "active",
                 participant_session_id: @participant_session_id,
               }

          user.reload
          expect(user.user_status.emoji).to eq("studio_microphone")
          expect(user.user_status.description).to eq("In #{room.name}")
        end

        it "skips status refresh when skip_status metadata is set" do
          Live::ParticipantTracker.update_metadata(
            room.id,
            user.id,
            { role: "participant", skip_status: true },
          )
          user.clear_status!

          post "/live/rooms/#{room.id}/heartbeat.json",
               params: {
                 participant_session_id: @participant_session_id,
               }

          user.reload
          expect(user.user_status).to be_nil
        end
      end

      context "when the room is private" do
        it "returns 403 for a non-member who can create rooms" do
          sign_in(user)

          post "/live/rooms/#{private_room.id}/heartbeat.json"

          expect(response.status).to eq(403)
          expect(Live::ParticipantTracker.user_ids(private_room.id)).not_to include(user.id)
        end
      end
    end

    context "with LiveKit support" do
      include_context "with LiveKit support"

      before { sign_in(user) }

      it "refreshes the transport pin ttl" do
        configure_livekit!
        post "/live/rooms/#{room.id}/join.json"
        participant_session_id = response.parsed_body["participant_session_id"]

        key = "#{Live::ParticipantTracker::KEY_NAMESPACE}:#{room.id}:transport"
        Discourse.redis.expire(key, 1)

        post "/live/rooms/#{room.id}/heartbeat.json",
             params: {
               participant_session_id: participant_session_id,
             }

        expect(Discourse.redis.ttl(key)).to be > 1
      end
    end

    context "with a listener in a stage room" do
      include_context "with a listener in a stage room"

      context "when an invited listener's presence has lapsed" do
        before do
          Live::ParticipantTracker.set_speak_invitation(room.id, listener.id, inviter: room_owner)
          Live::ParticipantTracker.expire_presence(room.id, listener.id)
          sign_in(listener)
        end

        it "drops the invitation when a heartbeat resumes presence" do
          post "/live/rooms/#{room.id}/heartbeat.json",
               params: {
                 participant_session_id: @listener_session_id,
               }

          expect(response.status).to eq(204)
          expect(Live::ParticipantTracker.user_ids(room.id)).to include(listener.id)
          expect(Live::ParticipantTracker.speak_invitation(room.id, listener.id)).to be_nil
        end
      end

      it "resumes a session speaker demoted while their presence had lapsed as a listener" do
        Live::StageRoles.grant_session_speaker!(room, listener)
        Live::ParticipantTracker.expire_presence(room.id, listener.id)
        Live::StageRoles.assign_role!(room, listener, role: Live::RoomMembership::ROLE_PARTICIPANT)
        expect(Live::ParticipantTracker.get_metadata(room.id, listener.id)[:role]).to eq("speaker")

        sign_in(listener)
        post "/live/rooms/#{room.id}/heartbeat.json",
             params: {
               participant_session_id: @listener_session_id,
             }

        expect(response.status).to eq(204)
        metadata = Live::ParticipantTracker.get_metadata(room.id, listener.id)
        expect(metadata[:role]).to eq("participant")
        expect(metadata[:is_muted]).to eq(true)
      end
    end
  end

  describe "#kick" do
    context "with public and private rooms" do
      include_context "with public and private rooms"

      context "with another participant in the room" do
        before { Live::ParticipantTracker.add(room.id, other_participant.id) }

        it "allows room manager to kick participants" do
          sign_in(staff)

          published = []
          allow(MessageBus).to receive(:publish) { |channel, data, opts|
            published << [channel, data, opts]
          }

          delete "/live/rooms/#{room.id}/kick.json", params: { user_id: other_participant.id }

          expect(response.status).to eq(204)
          expect(Live::ParticipantTracker.user_ids(room.id)).not_to include(other_participant.id)

          kick_message = published.find { |(_, data)| data[:type] == "kicked" }
          expect(kick_message).to be_present
          expect(kick_message[2][:user_ids]).to eq([other_participant.id])
        end

        it "prevents non-managers from kicking" do
          low_trust_user = Fabricate(:user, trust_level: TrustLevel[0])
          sign_in(low_trust_user)

          delete "/live/rooms/#{room.id}/kick.json", params: { user_id: other_participant.id }

          expect(response.status).to eq(403)
        end

        it "prevents kicking oneself" do
          sign_in(staff)

          delete "/live/rooms/#{room.id}/kick.json", params: { user_id: staff.id }

          expect(response.status).to eq(400)
        end

        it "clears kicked user's Live status" do
          SiteSetting.enable_user_status = true
          SiteSetting.live_auto_status_enabled = true
          sign_in(staff)
          other_participant.set_status!("In #{room.name}", "studio_microphone", 2.minutes.from_now)

          delete "/live/rooms/#{room.id}/kick.json", params: { user_id: other_participant.id }

          expect(response.status).to eq(204)
          other_participant.reload
          expect(other_participant.user_status).to be_nil
        end

        it "keeps the kicked user out when their racing heartbeat lands after the kick" do
          sign_in(staff)
          delete "/live/rooms/#{room.id}/kick.json", params: { user_id: other_participant.id }

          sign_in(other_participant)
          post "/live/rooms/#{room.id}/heartbeat.json"

          expect(response.status).to eq(204)
          expect(Live::ParticipantTracker.user_ids(room.id)).not_to include(other_participant.id)
        end

        it "prevents kicking the room creator" do
          sign_in(staff)
          other_room = Fabricate(:live_room, creator: user, public: true)
          Live::ParticipantTracker.add(other_room.id, user.id)

          delete "/live/rooms/#{other_room.id}/kick.json", params: { user_id: user.id }

          expect(response.status).to eq(400)
        end
      end

      context "when the room is private" do
        before { Live::ParticipantTracker.add(private_room.id, private_room_member.id) }

        it "returns 403 for a non-member who can create rooms" do
          sign_in(user)

          delete "/live/rooms/#{private_room.id}/kick.json",
                 params: {
                   user_id: private_room_member.id,
                 }

          expect(response.status).to eq(403)
          expect(Live::ParticipantTracker.user_ids(private_room.id)).to include(
            private_room_member.id,
          )
        end
      end
    end

    context "with LiveKit support" do
      include_context "with LiveKit support"

      fab!(:admin)

      before { sign_in(admin) }

      it "evicts the kicked user's media session from a livekit-pinned room" do
        configure_livekit!
        Live::ParticipantTracker.pin_transport!(room.id, "livekit")
        Live::ParticipantTracker.add(room.id, other_user.id)
        stub =
          stub_request(
            :post,
            "https://livekit.example.com/twirp/livekit.RoomService/RemoveParticipant",
          ).with(
            body: { identity: other_user.id.to_s, room: Live::Livekit.room_name(room) }.to_json,
          )

        delete "/live/rooms/#{room.id}/kick.json", params: { user_id: other_user.id }

        expect(response.status).to eq(204)
        expect(stub).to have_been_requested
      end

      it "still succeeds when LiveKit is down" do
        configure_livekit!
        Live::ParticipantTracker.pin_transport!(room.id, "livekit")
        Live::ParticipantTracker.add(room.id, other_user.id)
        stub_request(
          :post,
          "https://livekit.example.com/twirp/livekit.RoomService/RemoveParticipant",
        ).to_timeout

        delete "/live/rooms/#{room.id}/kick.json", params: { user_id: other_user.id }

        expect(response.status).to eq(204)
      end

      it "makes zero HTTP calls for a mesh room" do
        configure_livekit!
        Live::ParticipantTracker.pin_transport!(room.id, "mesh")
        Live::ParticipantTracker.add(room.id, other_user.id)
        stub = stub_request(:post, %r{\Ahttps://livekit\.example\.com/twirp/})

        delete "/live/rooms/#{room.id}/kick.json", params: { user_id: other_user.id }

        expect(response.status).to eq(204)
        expect(stub).not_to have_been_requested
      end
    end

    context "with an agent-enabled call" do
      include_context "with an agent-enabled call"

      it "allows the admin to immediately invite the bot again" do
        sign_in(admin)
        post "/live/rooms/#{room.id}/invite_agent.json", params: { agent_name: "assistant" }
        bot = Live::AgentBot.user
        stub_request(
          :post,
          "https://test.livekit.cloud/twirp/livekit.RoomService/RemoveParticipant",
        ).to_return(status: 200, body: "{}")

        delete "/live/rooms/#{room.id}/kick.json", params: { user_id: bot.id }

        expect(response.status).to eq(204)
        post "/live/rooms/#{room.id}/invite_agent.json", params: { agent_name: "assistant" }
        expect(response.status).to eq(201)
        expect(@dispatch).to have_been_requested.twice
      end
    end
  end

  describe "#toggle_mute" do
    include_context "with public and private rooms"

    before { @participant_session_id = establish_presence!(room, user) }

    it "sets muted metadata and broadcasts participants" do
      sign_in(user)

      published = []
      allow(MessageBus).to receive(:publish) { |channel, data, opts|
        published << [channel, data, opts]
      }

      post "/live/rooms/#{room.id}/toggle_mute.json",
           params: {
             muted: true,
             participant_session_id: @participant_session_id,
           }

      expect(response.status).to eq(204)

      metadata = Live::ParticipantTracker.get_metadata(room.id, user.id)
      expect(metadata[:is_muted]).to eq(true)

      participants_message = published.find { |(_, data)| data[:type] == "participants" }
      expect(participants_message).to be_present
      muted_participant = participants_message[1][:participants].find { |p| p[:id] == user.id }
      expect(muted_participant[:is_muted]).to eq(true)
    end

    it "unmutes when muted is false" do
      sign_in(user)
      Live::ParticipantTracker.update_metadata(room.id, user.id, { is_muted: true })

      post "/live/rooms/#{room.id}/toggle_mute.json",
           params: {
             muted: false,
             participant_session_id: @participant_session_id,
           }

      expect(response.status).to eq(204)

      metadata = Live::ParticipantTracker.get_metadata(room.id, user.id)
      expect(metadata[:is_muted]).to eq(false)
    end

    it "sets deafened metadata" do
      sign_in(user)

      post "/live/rooms/#{room.id}/toggle_mute.json",
           params: {
             muted: true,
             deafened: true,
             participant_session_id: @participant_session_id,
           }

      expect(response.status).to eq(204)

      metadata = Live::ParticipantTracker.get_metadata(room.id, user.id)
      expect(metadata[:is_muted]).to eq(true)
      expect(metadata[:is_deafened]).to eq(true)
    end

    it "requires authentication" do
      post "/live/rooms/#{room.id}/toggle_mute.json", params: { muted: true }

      expect(response.status).to eq(403)
    end
  end

  describe "#state" do
    include_context "with public and private rooms"

    before do
      @participant_session_id = establish_presence!(room, user)
      sign_in(user)
    end

    it "rejects a state change without a participant session" do
      post "/live/rooms/#{room.id}/state.json", params: { watching: true }

      expect(response.status).to eq(403)
      expect(Live::ParticipantTracker.get_metadata(room.id, user.id)[:watching_video]).to be_nil
    end

    it "sets video metadata and broadcasts participants" do
      published = []
      allow(MessageBus).to receive(:publish) { |channel, data, opts|
        published << [channel, data, opts]
      }

      post "/live/rooms/#{room.id}/state.json",
           params: {
             video: true,
             participant_session_id: @participant_session_id,
           }

      expect(response.status).to eq(204)

      metadata = Live::ParticipantTracker.get_metadata(room.id, user.id)
      expect(metadata[:is_video_on]).to eq(true)

      participants_message = published.find { |(_, data)| data[:type] == "participants" }
      expect(participants_message).to be_present
      participant = participants_message[1][:participants].find { |entry| entry[:id] == user.id }
      expect(participant[:is_video_on]).to eq(true)
    end

    it "sets screen sharing and watching metadata" do
      post "/live/rooms/#{room.id}/state.json",
           params: {
             screen: true,
             watching: true,
             participant_session_id: @participant_session_id,
           }

      expect(response.status).to eq(204)

      metadata = Live::ParticipantTracker.get_metadata(room.id, user.id)
      expect(metadata[:is_screen_sharing]).to eq(true)
      expect(metadata[:watching_video]).to eq(true)
    end

    it "sets and clears the transcribing flag" do
      post "/live/rooms/#{room.id}/state.json",
           params: {
             transcribing: true,
             participant_session_id: @participant_session_id,
           }

      expect(response.status).to eq(204)
      metadata = Live::ParticipantTracker.get_metadata(room.id, user.id)
      expect(metadata[:is_transcribing]).to eq(true)

      post "/live/rooms/#{room.id}/state.json",
           params: {
             transcribing: false,
             participant_session_id: @participant_session_id,
           }

      metadata = Live::ParticipantTracker.get_metadata(room.id, user.id)
      expect(metadata[:is_transcribing]).to eq(false)
    end

    context "when recording locally" do
      it "sets and clears the recording flag for allowed users" do
        SiteSetting.live_local_recording_allowed_groups = Group::AUTO_GROUPS[:trust_level_0]

        post "/live/rooms/#{room.id}/state.json",
             params: {
               recording_locally: true,
               participant_session_id: @participant_session_id,
             }

        expect(response.status).to eq(204)
        metadata = Live::ParticipantTracker.get_metadata(room.id, user.id)
        expect(metadata[:is_recording_locally]).to eq(true)

        post "/live/rooms/#{room.id}/state.json",
             params: {
               recording_locally: false,
               participant_session_id: @participant_session_id,
             }

        metadata = Live::ParticipantTracker.get_metadata(room.id, user.id)
        expect(metadata[:is_recording_locally]).to eq(false)
      end

      it "rejects starting when the user's groups can't record" do
        SiteSetting.live_local_recording_allowed_groups = ""

        post "/live/rooms/#{room.id}/state.json",
             params: {
               recording_locally: true,
               participant_session_id: @participant_session_id,
             }

        expect(response.status).to eq(403)
        metadata = Live::ParticipantTracker.get_metadata(room.id, user.id)
        expect(metadata[:is_recording_locally]).to be_nil
      end

      # Losing the permission mid-recording must not strand the indicator.
      it "always allows clearing the flag" do
        SiteSetting.live_local_recording_allowed_groups = ""

        post "/live/rooms/#{room.id}/state.json",
             params: {
               recording_locally: false,
               participant_session_id: @participant_session_id,
             }

        expect(response.status).to eq(204)
      end
    end

    it "rejects video when no group is allowed to share a camera" do
      SiteSetting.live_video_allowed_groups = ""

      post "/live/rooms/#{room.id}/state.json",
           params: {
             video: true,
             participant_session_id: @participant_session_id,
           }

      expect(response.status).to eq(403)
    end

    it "rejects screen sharing when no group is allowed to share a screen" do
      SiteSetting.live_screen_share_allowed_groups = ""

      post "/live/rooms/#{room.id}/state.json",
           params: {
             screen: true,
             participant_session_id: @participant_session_id,
           }

      expect(response.status).to eq(403)
    end

    it "allows a camera when only screen sharing is disallowed" do
      SiteSetting.live_screen_share_allowed_groups = ""

      post "/live/rooms/#{room.id}/state.json",
           params: {
             video: true,
             participant_session_id: @participant_session_id,
           }

      expect(response.status).to eq(204)
      expect(Live::ParticipantTracker.get_metadata(room.id, user.id)[:is_video_on]).to eq(true)
    end

    it "rejects video when the room has video disabled" do
      room.update!(video_enabled: false)

      post "/live/rooms/#{room.id}/state.json",
           params: {
             video: true,
             participant_session_id: @participant_session_id,
           }

      expect(response.status).to eq(403)
    end

    it "rejects video from a stage listener" do
      room.update!(room_type: Live::Room::ROOM_TYPE_STAGE)

      post "/live/rooms/#{room.id}/state.json",
           params: {
             video: true,
             participant_session_id: @participant_session_id,
           }

      expect(response.status).to eq(403)
    end

    it "rejects screen share from a stage listener" do
      room.update!(room_type: Live::Room::ROOM_TYPE_STAGE)

      post "/live/rooms/#{room.id}/state.json",
           params: {
             screen: true,
             participant_session_id: @participant_session_id,
           }

      expect(response.status).to eq(403)
    end

    it "allows video from a stage speaker" do
      room.update!(room_type: Live::Room::ROOM_TYPE_STAGE)
      room.room_memberships.create!(user: user, role: Live::RoomMembership::ROLE_SPEAKER)

      post "/live/rooms/#{room.id}/state.json",
           params: {
             video: true,
             participant_session_id: @participant_session_id,
           }

      expect(response.status).to eq(204)
      metadata = Live::ParticipantTracker.get_metadata(room.id, user.id)
      expect(metadata[:is_video_on]).to eq(true)
    end

    it "allows screen share from a stage speaker" do
      room.update!(room_type: Live::Room::ROOM_TYPE_STAGE)
      room.room_memberships.create!(user: user, role: Live::RoomMembership::ROLE_SPEAKER)

      post "/live/rooms/#{room.id}/state.json",
           params: {
             screen: true,
             participant_session_id: @participant_session_id,
           }

      expect(response.status).to eq(204)
    end

    it "rejects video when the publisher limit is reached" do
      SiteSetting.live_video_max_publishers = 2

      publishers = Fabricate.times(2, :user)
      publishers.each do |publisher|
        Live::ParticipantTracker.add(room.id, publisher.id)
        Live::ParticipantTracker.update_metadata(room.id, publisher.id, { is_video_on: true })
      end

      post "/live/rooms/#{room.id}/state.json",
           params: {
             video: true,
             participant_session_id: @participant_session_id,
           }

      expect(response.status).to eq(400)
    end

    it "allows an existing publisher to keep publishing at the limit" do
      SiteSetting.live_video_max_publishers = 2

      publisher = Fabricate(:user)
      Live::ParticipantTracker.add(room.id, publisher.id)
      Live::ParticipantTracker.update_metadata(room.id, publisher.id, { is_video_on: true })
      Live::ParticipantTracker.update_metadata(room.id, user.id, { is_video_on: true })

      post "/live/rooms/#{room.id}/state.json",
           params: {
             video: true,
             participant_session_id: @participant_session_id,
           }

      expect(response.status).to eq(204)
    end

    it "allows turning video off even when video is disallowed" do
      Live::ParticipantTracker.update_metadata(room.id, user.id, { is_video_on: true })
      room.update!(video_enabled: false)

      post "/live/rooms/#{room.id}/state.json",
           params: {
             video: false,
             participant_session_id: @participant_session_id,
           }

      expect(response.status).to eq(204)
      metadata = Live::ParticipantTracker.get_metadata(room.id, user.id)
      expect(metadata[:is_video_on]).to eq(false)
    end

    it "rejects a request with no supported state field" do
      post "/live/rooms/#{room.id}/state.json",
           params: {
             participant_session_id: @participant_session_id,
             something_else: true,
           }

      expect(response.status).to eq(400)
    end

    it "publishes nothing when the request changes no state" do
      post "/live/rooms/#{room.id}/state.json",
           params: {
             muted: true,
             participant_session_id: @participant_session_id,
           }

      messages =
        MessageBus.track_publish(Live.room_channel(room.id)) do
          post "/live/rooms/#{room.id}/state.json",
               params: {
                 muted: true,
                 participant_session_id: @participant_session_id,
               }
        end

      expect(response.status).to eq(204)
      expect(messages).to be_empty
    end

    it "still updates mute state through the toggle_mute alias" do
      post "/live/rooms/#{room.id}/toggle_mute.json",
           params: {
             muted: true,
             participant_session_id: @participant_session_id,
           }

      expect(response.status).to eq(204)
      metadata = Live::ParticipantTracker.get_metadata(room.id, user.id)
      expect(metadata[:is_muted]).to eq(true)
    end
  end

  describe "#update" do
    context "with public and private rooms" do
      include_context "with public and private rooms"

      it "lets a room manager toggle video_enabled" do
        sign_in(staff)

        put "/live/rooms/#{room.id}.json", params: { room: { video_enabled: false } }

        expect(response.status).to eq(200)
        expect(room.reload.video_enabled).to eq(false)
        expect(response.parsed_body["room"]["video_enabled"]).to eq(false)
      end

      it "returns 403 for a non-member who can create rooms" do
        sign_in(user)

        expect {
          put "/live/rooms/#{private_room.id}.json", params: { room: { name: "Hijacked" } }
        }.not_to change { private_room.reload.name }

        expect(response.status).to eq(403)
      end

      it "returns 403 for a plain participant member" do
        sign_in(private_room_member)

        put "/live/rooms/#{private_room.id}.json", params: { room: { name: "Hijacked" } }

        expect(response.status).to eq(403)
      end

      it "lets the creator update their room" do
        sign_in(room_owner)

        put "/live/rooms/#{private_room.id}.json", params: { room: { name: "New name" } }

        expect(response.status).to eq(200)
        expect(private_room.reload.name).to eq("New name")
      end

      it "lets a room manager change the slug" do
        sign_in(room_owner)

        put "/live/rooms/#{private_room.id}.json", params: { room: { slug: "New Hangout" } }

        expect(response.status).to eq(200)
        expect(private_room.reload.slug).to eq("new-hangout")
      end

      it "keeps a stage room's type when an update sends an unknown room_type" do
        private_room.update!(room_type: Live::Room::ROOM_TYPE_STAGE)
        sign_in(room_owner)

        put "/live/rooms/#{private_room.id}.json", params: { room: { room_type: "arena" } }

        expect(response.status).to eq(400)
        expect(private_room.reload.stage?).to eq(true)
      end

      it "stores max_quality_profile by name and serializes it back" do
        sign_in(room_owner)

        put "/live/rooms/#{private_room.id}.json", params: { room: { max_quality_profile: "high" } }

        expect(response.status).to eq(200)
        expect(private_room.reload.max_quality_profile).to eq(Live::Room::QUALITY_PROFILES["high"])
        expect(response.parsed_body["room"]["max_quality_profile"]).to eq("high")
      end

      it "kicks participants who no longer qualify when the room is made private" do
        resuming_user = Fabricate(:user)
        room.update!(creator: room_owner)
        room.room_memberships.create!(user: other_participant)
        Live::ParticipantTracker.add(room.id, user.id)
        Live::ParticipantTracker.add(room.id, other_participant.id)
        Live::ParticipantTracker.add(room.id, resuming_user.id)
        Live::ParticipantTracker.update_metadata(room.id, resuming_user.id, { role: "participant" })
        Live::ParticipantTracker.create_participant_session!(room.id, resuming_user.id)
        Live::ParticipantTracker.expire_presence(room.id, resuming_user.id)
        sign_in(room_owner)

        messages =
          MessageBus.track_publish(Live.room_channel(room.id)) do
            put "/live/rooms/#{room.id}.json", params: { room: { public: false } }
          end

        expect(response.status).to eq(200)
        expect(
          messages.select { |m| m.data[:type] == "kicked" }.flat_map(&:user_ids),
        ).to contain_exactly(user.id, resuming_user.id)
        expect(Live::ParticipantTracker.user_ids(room.id)).to contain_exactly(other_participant.id)
        expect(Live::ParticipantTracker.participant_session?(room.id, resuming_user.id)).to eq(
          false,
        )
      end

      it "clears the room-level quality cap when set to site_default" do
        private_room.update!(max_quality_profile: Live::Room::QUALITY_PROFILES["standard"])
        sign_in(room_owner)

        put "/live/rooms/#{private_room.id}.json",
            params: {
              room: {
                max_quality_profile: "site_default",
              },
            }

        expect(response.status).to eq(200)
        expect(private_room.reload.max_quality_profile).to be_nil
      end

      it "downgrades remaining members' live and AFK statuses when a public room becomes private" do
        SiteSetting.enable_user_status = true
        SiteSetting.live_auto_status_enabled = true
        room.update!(creator: room_owner)
        room.room_memberships.create!(user: user)
        room.room_memberships.create!(user: other_participant)
        Live::ParticipantTracker.add(room.id, user.id)
        Live::ParticipantTracker.add(room.id, other_participant.id)
        Live::UserStatusManager.set_live_status(user, room)
        Live::UserStatusManager.set_live_status(other_participant, room)
        Live::UserStatusManager.set_afk_status(other_participant, room)
        sign_in(room_owner)

        put "/live/rooms/#{room.id}.json", params: { room: { public: false } }

        expect(response.status).to eq(200)
        expect(user.reload.user_status.emoji).to eq("studio_microphone")
        expect(user.user_status.description).to eq("In a live room")
        expect(user.user_status.description).not_to include(room.name)
        expect(other_participant.reload.user_status.emoji).to eq("zzz")
        expect(other_participant.user_status.description).to eq("AFK in a live room")
        expect(other_participant.user_status.description).not_to include(room.name)
      end
    end

    context "with LiveKit support" do
      include_context "with LiveKit support"

      fab!(:admin)

      it "evicts a non-member only LiveKit still lists when the room is made private" do
        configure_livekit!
        Live::ParticipantTracker.pin_transport!(room.id, "livekit")
        stub_request(
          :post,
          "https://livekit.example.com/twirp/livekit.RoomService/ListParticipants",
        ).to_return(status: 200, body: { participants: [{ identity: other_user.id.to_s }] }.to_json)
        remove_stub =
          stub_request(
            :post,
            "https://livekit.example.com/twirp/livekit.RoomService/RemoveParticipant",
          ).with(
            body: { identity: other_user.id.to_s, room: Live::Livekit.room_name(room) }.to_json,
          )
        sign_in(admin)

        put "/live/rooms/#{room.id}.json", params: { room: { public: false } }

        expect(response.status).to eq(200)
        expect(remove_stub).to have_been_requested.once
      end

      it "evicts a non-member LiveKit still lists after the transport pin expired" do
        configure_livekit!
        stub_request(
          :post,
          "https://livekit.example.com/twirp/livekit.RoomService/ListParticipants",
        ).to_return(status: 200, body: { participants: [{ identity: other_user.id.to_s }] }.to_json)
        remove_stub =
          stub_request(
            :post,
            "https://livekit.example.com/twirp/livekit.RoomService/RemoveParticipant",
          ).with(
            body: { identity: other_user.id.to_s, room: Live::Livekit.room_name(room) }.to_json,
          )
        sign_in(admin)

        put "/live/rooms/#{room.id}.json", params: { room: { public: false } }

        expect(response.status).to eq(200)
        expect(remove_stub).to have_been_requested.once
      end

      it "removes a dispatched agent when the room is made private" do
        configure_livekit!
        SiteSetting.live_livekit_url = "wss://test.livekit.cloud"
        SiteSetting.live_livekit_agent_enabled = true
        Live::ParticipantTracker.pin_transport!(room.id, "livekit")
        Live::ParticipantTracker.add(room.id, admin.id)
        dispatch = nil
        stub_request(
          :post,
          "https://test.livekit.cloud/twirp/livekit.AgentDispatchService/CreateDispatch",
        ).to_return do |request|
          dispatch = JSON.parse(request.body).merge("id" => "AD_test")
          { status: 200, body: dispatch.to_json }
        end
        stub_request(
          :post,
          "https://test.livekit.cloud/twirp/livekit.AgentDispatchService/ListDispatch",
        ).to_return { { status: 200, body: { agentDispatches: [dispatch] }.to_json } }
        stub_request(
          :post,
          "https://test.livekit.cloud/twirp/livekit.RoomService/ListParticipants",
        ).to_return(status: 200, body: { participants: [] }.to_json)
        delete_stub =
          stub_request(
            :post,
            "https://test.livekit.cloud/twirp/livekit.AgentDispatchService/DeleteDispatch",
          ).to_return(status: 200, body: "{}")
        Live::AgentDispatcher.dispatch!(room:, agent_name: "assistant")
        sign_in(admin)

        put "/live/rooms/#{room.id}.json", params: { room: { public: false } }

        expect(response.status).to eq(200)
        expect(delete_stub).to have_been_requested.once
      end

      describe "per-room policy" do
        fab!(:managed_room) { Fabricate(:live_room, creator: user, public: true) }

        before do
          configure_livekit!
          SiteSetting.live_livekit_room_policy = "per_room"
        end

        after { Live::ParticipantTracker.clear(managed_room.id) }

        it "lets a room manager toggle the flag" do
          sign_in(user)

          put "/live/rooms/#{managed_room.id}.json", params: { room: { livekit_enabled: true } }

          expect(response.status).to eq(200)
          expect(managed_room.reload.livekit_enabled).to eq(true)
          expect(response.parsed_body["room"]["livekit_enabled"]).to eq(true)
        end

        it "accepts a stale form's flag but the resolver ignores it once the policy changed" do
          SiteSetting.live_livekit_room_policy = "disabled"
          sign_in(user)

          put "/live/rooms/#{managed_room.id}.json", params: { room: { livekit_enabled: true } }

          expect(response.status).to eq(200)
          expect(managed_room.reload.livekit_enabled).to eq(true)

          post "/live/rooms/#{managed_room.id}/join.json"
          expect(response.parsed_body["transport"]).to eq("mesh")
        end
      end
    end
  end

  describe "#destroy" do
    context "with public and private rooms" do
      include_context "with public and private rooms"

      it "returns 403 for a non-member who can create rooms" do
        sign_in(user)

        delete "/live/rooms/#{private_room.id}.json"

        expect(response.status).to eq(403)
        expect(Live::Room.exists?(private_room.id)).to eq(true)
      end

      it "lets the creator destroy their room" do
        sign_in(room_owner)

        delete "/live/rooms/#{private_room.id}.json"

        expect(response.status).to eq(200)
        expect(Live::Room.exists?(private_room.id)).to eq(false)
      end

      it "returns 403 for a room moderator who is not the creator" do
        private_room.room_memberships.create!(
          user: other_participant,
          role: Live::RoomMembership::ROLE_MODERATOR,
        )
        sign_in(other_participant)

        delete "/live/rooms/#{private_room.id}.json"

        expect(response.status).to eq(403)
        expect(Live::Room.exists?(private_room.id)).to eq(true)
      end

      it "serializes can_delete for the creator" do
        sign_in(room_owner)

        get "/live/rooms/#{private_room.id}.json"

        expect(response.parsed_body.dig("room", "can_delete")).to eq(true)
      end

      it "broadcasts the destroy to the members the room had" do
        sign_in(room_owner)

        messages =
          MessageBus.track_publish(Live.room_index_channel) do
            delete "/live/rooms/#{private_room.id}.json"
          end

        expect(response.status).to eq(200)
        destroy_message = messages.find { |message| message.data[:type] == :destroyed }
        expect(destroy_message).to be_present
        expect(destroy_message.user_ids).to contain_exactly(room_owner.id, private_room_member.id)
      end
    end

    context "with LiveKit support" do
      include_context "with LiveKit support"

      fab!(:admin)

      before { sign_in(admin) }

      it "deletes a livekit-pinned room from the SFU and clears the pin" do
        configure_livekit!
        Live::ParticipantTracker.pin_transport!(room.id, "livekit")
        stub =
          stub_request(
            :post,
            "https://livekit.example.com/twirp/livekit.RoomService/DeleteRoom",
          ).with(body: { room: Live::Livekit.room_name(room) }.to_json)

        delete "/live/rooms/#{room.id}.json"

        expect(response.status).to eq(200)
        expect(stub).to have_been_requested
        expect(Live::ParticipantTracker.pinned_transport(room.id)).to be_nil
      end

      it "makes zero HTTP calls for a mesh room" do
        configure_livekit!
        Live::ParticipantTracker.pin_transport!(room.id, "mesh")
        stub = stub_request(:post, %r{\Ahttps://livekit\.example\.com/twirp/})

        delete "/live/rooms/#{room.id}.json"

        expect(response.status).to eq(200)
        expect(stub).not_to have_been_requested
      end
    end
  end

  describe "#participants" do
    include_context "with public and private rooms"

    before { Live::ParticipantTracker.add(private_room.id, private_room_member.id) }

    it "returns 403 for a non-member who can create rooms" do
      sign_in(user)

      get "/live/rooms/#{private_room.id}/participants.json"

      expect(response.status).to eq(403)
    end

    it "returns the participant list to a member" do
      sign_in(private_room_member)

      get "/live/rooms/#{private_room.id}/participants.json"

      expect(response.status).to eq(200)
      participant_ids = response.parsed_body["participants"].map { |p| p["id"] }
      expect(participant_ids).to include(private_room_member.id)
    end

    it "carries each participant's media entitlements, like the broadcast roster" do
      SiteSetting.live_video_allowed_groups = Group::AUTO_GROUPS[:logged_in_users]
      SiteSetting.live_screen_share_allowed_groups = ""
      sign_in(private_room_member)

      get "/live/rooms/#{private_room.id}/participants.json"

      entry = response.parsed_body["participants"].find { |p| p["id"] == private_room_member.id }
      expect(entry).to include("can_publish_video" => true, "can_screen_share" => false)
    end

    it "lists a member whose presence lapsed but whose session is resumable as reconnecting" do
      sign_in(user)
      Live::ParticipantTracker.add(room.id, user.id)
      Live::ParticipantTracker.add(room.id, other_participant.id)
      Live::ParticipantTracker.update_metadata(
        room.id,
        other_participant.id,
        { role: "participant" },
      )
      Live::ParticipantTracker.create_participant_session!(room.id, other_participant.id)
      Live::ParticipantTracker.pin_transport!(room.id, "mesh")
      Live::ParticipantTracker.expire_presence(room.id, other_participant.id)

      get "/live/rooms/#{room.id}/participants.json"

      expect(response.status).to eq(200)
      participants = response.parsed_body["participants"]
      expect(participants.map { |p| p["id"] }).to contain_exactly(user.id, other_participant.id)
      expect(participants.find { |p| p["id"] == other_participant.id }).to include(
        "reconnecting" => true,
      )
      expect(participants.find { |p| p["id"] == user.id }).not_to have_key("reconnecting")
    end

    it "lists a reconnecting stage member with their current role, not the one stored before they lapsed" do
      room.update!(room_type: Live::Room::ROOM_TYPE_STAGE)
      sign_in(user)
      Live::ParticipantTracker.pin_transport!(room.id, "mesh")
      Live::ParticipantTracker.add(room.id, user.id)
      Live::ParticipantTracker.add(room.id, other_participant.id)
      Live::ParticipantTracker.update_metadata(
        room.id,
        other_participant.id,
        { role: "speaker", is_muted: false },
      )
      Live::ParticipantTracker.create_participant_session!(room.id, other_participant.id)
      Live::ParticipantTracker.expire_presence(room.id, other_participant.id)

      get "/live/rooms/#{room.id}/participants.json"

      entry = response.parsed_body["participants"].find { |p| p["id"] == other_participant.id }
      expect(entry).to include("reconnecting" => true, "role" => "participant", "is_muted" => true)
    end

    it "drops the raised hand of a reconnecting stage member approved while away" do
      room.update!(room_type: Live::Room::ROOM_TYPE_STAGE)
      sign_in(user)
      Live::ParticipantTracker.pin_transport!(room.id, "mesh")
      Live::ParticipantTracker.add(room.id, user.id)
      Live::ParticipantTracker.add(room.id, other_participant.id)
      Live::ParticipantTracker.update_metadata(
        room.id,
        other_participant.id,
        { role: "participant", hand_raised_at: 123.0 },
      )
      Live::ParticipantTracker.create_participant_session!(room.id, other_participant.id)
      Live::ParticipantTracker.expire_presence(room.id, other_participant.id)
      Live::StageRoles.grant_session_speaker!(room, other_participant)

      get "/live/rooms/#{room.id}/participants.json"

      entry = response.parsed_body["participants"].find { |p| p["id"] == other_participant.id }
      expect(entry).to include("reconnecting" => true, "role" => "speaker")
      expect(entry).not_to have_key("hand_raised_at")
    end
  end

  describe "#signal" do
    context "with public and private rooms" do
      include_context "with public and private rooms"

      context "with other participants in the room" do
        before do
          sign_in(user)
          @participant_session_id = establish_presence!(room, user)
          establish_presence!(room, staff)
          establish_presence!(room, other_participant)
        end

        it "rejects missing payloads" do
          post "/live/rooms/#{room.id}/signal.json",
               params: {
                 payload: {
                 },
                 participant_session_id: @participant_session_id,
               }

          expect(response.status).to eq(400)
        end

        it "relays ICE candidate payloads with the server-serialized sender" do
          candidate_payload = {
            candidate: "candidate:347230118 1 udp 41819902 203.0.113.1 54400 typ host",
            sdpMid: "0",
            sdpMLineIndex: 0,
            usernameFragment: "abc123",
          }

          messages =
            MessageBus.track_publish(Live.room_signal_channel(room.id)) do
              post "/live/rooms/#{room.id}/signal.json",
                   params: {
                     payload: {
                       type: "candidate",
                       candidate: candidate_payload,
                       recipient_id: staff.id,
                     },
                     participant_session_id: @participant_session_id,
                   }
            end

          expect(response.status).to eq(204)
          expect(messages.size).to eq(1)

          message = messages.first
          expect(message.data[:type]).to eq("signal")
          expect(message.data[:room_id]).to eq(room.id)
          expect(message.data[:sender_id]).to eq(user.id)
          expect(message.data[:sender][:username]).to eq(user.username)
          expect(message.data[:events].size).to eq(1)
          expect(message.data[:events].first[:type]).to eq("candidate")
          expect(message.data[:events].first[:candidate][:candidate]).to eq(
            candidate_payload[:candidate],
          )
          expect(message.user_ids).to eq([staff.id])
        end

        it "accepts batched events payloads" do
          messages =
            MessageBus.track_publish(Live.room_signal_channel(room.id)) do
              post "/live/rooms/#{room.id}/signal.json",
                   params: {
                     payload: {
                       recipient_id: staff.id,
                       events: [
                         { type: "offer", sdp: "v=0" },
                         {
                           type: "candidate",
                           candidate: {
                             candidate: "candidate:1 1 udp 2122260223 10.0.0.1 8998 typ host",
                           },
                         },
                       ],
                     },
                     participant_session_id: @participant_session_id,
                   }
            end

          expect(response.status).to eq(204)
          expect(messages.size).to eq(1)

          message = messages.first
          expect(message.data[:sender_id]).to eq(user.id)
          expect(message.user_ids).to eq([staff.id])

          events = message.data[:events]
          expect(events.map { |event| event[:type] }).to eq(%w[offer candidate])
          expect(events.first[:sdp]).to eq("v=0")
          expect(events.last[:candidate][:candidate]).to eq(
            "candidate:1 1 udp 2122260223 10.0.0.1 8998 typ host",
          )
        end

        it "relays multi-recipient batched messages" do
          messages =
            MessageBus.track_publish(Live.room_signal_channel(room.id)) do
              post "/live/rooms/#{room.id}/signal.json",
                   params: {
                     payload: {
                       messages: [
                         { recipient_id: staff.id, events: [{ type: "offer", sdp: "v=0" }] },
                         {
                           recipient_id: other_participant.id,
                           events: [
                             {
                               type: "candidate",
                               candidate: {
                                 candidate: "candidate:1 1 udp 2122260223 10.0.0.1 8998 typ host",
                               },
                             },
                           ],
                         },
                       ],
                     },
                     participant_session_id: @participant_session_id,
                   }
            end

          expect(response.status).to eq(204)
          expect(messages.size).to eq(2)
          expect(messages.map { |message| message.data[:sender_id] }).to all(eq(user.id))

          offer = messages.find { |message| message.data[:events].first[:type] == "offer" }
          candidate = messages.find { |message| message.data[:events].first[:type] == "candidate" }

          expect(offer.data[:events].first[:sdp]).to eq("v=0")
          expect(offer.user_ids).to eq([staff.id])
          expect(candidate.data[:events].first[:candidate][:candidate]).to eq(
            "candidate:1 1 udp 2122260223 10.0.0.1 8998 typ host",
          )
          expect(candidate.user_ids).to eq([other_participant.id])
        end
      end

      context "when the room is private" do
        it "returns 403 for a non-member who can create rooms" do
          sign_in(user)

          post "/live/rooms/#{private_room.id}/signal.json",
               params: {
                 payload: {
                   type: "offer",
                   sdp: "v=0",
                   recipient_id: private_room_member.id,
                 },
               }

          expect(response.status).to eq(403)
        end
      end

      describe "validation" do
        before do
          sign_in(user)
          @participant_session_id = establish_presence!(room, user)
          establish_presence!(room, staff)
          establish_presence!(room, other_participant)
        end

        def post_signal_payload(payload)
          MessageBus.track_publish(Live.room_signal_channel(room.id)) do
            post "/live/rooms/#{room.id}/signal.json",
                 params: {
                   payload: payload,
                   participant_session_id: @participant_session_id,
                 },
                 as: :json
          end
        end

        def candidate_event(seq = 1)
          {
            type: "candidate",
            candidate: {
              candidate: "candidate:#{seq} 1 udp 2122260223 10.0.0.1 8998 typ host",
            },
          }
        end

        it "rejects an unknown event type and publishes nothing" do
          messages =
            post_signal_payload({ recipient_id: staff.id, events: [{ type: "datachannel" }] })

          expect(response.status).to eq(400)
          expect(messages).to be_empty
        end

        it "rejects an offer missing its sdp" do
          messages = post_signal_payload({ recipient_id: staff.id, events: [{ type: "offer" }] })

          expect(response.status).to eq(400)
          expect(messages).to be_empty
        end

        it "rejects an event carrying fields outside its type's shape" do
          messages =
            post_signal_payload(
              {
                recipient_id: staff.id,
                events: [{ type: "offer", sdp: "v=0", metadata: { room: "other" } }],
              },
            )

          expect(response.status).to eq(400)
          expect(messages).to be_empty
        end

        it "rejects a candidate whose body has unexpected keys" do
          messages =
            post_signal_payload(
              {
                recipient_id: staff.id,
                events: [{ type: "candidate", candidate: { candidate: "a", extra: "b" } }],
              },
            )

          expect(response.status).to eq(400)
          expect(messages).to be_empty
        end

        it "rejects an oversized sdp" do
          oversized = "a" * (Live::SignalValidator::MAX_SDP_BYTES + 1)
          messages =
            post_signal_payload(
              { recipient_id: staff.id, events: [{ type: "offer", sdp: oversized }] },
            )

          expect(response.status).to eq(400)
          expect(messages).to be_empty
        end

        it "rejects an oversized candidate" do
          oversized = "a" * (Live::SignalValidator::MAX_CANDIDATE_BYTES + 1)
          messages =
            post_signal_payload(
              {
                recipient_id: staff.id,
                events: [{ type: "candidate", candidate: { candidate: oversized } }],
              },
            )

          expect(response.status).to eq(400)
          expect(messages).to be_empty
        end

        it "rejects a batch with more events than one recipient may receive" do
          events =
            (Live::SignalValidator::MAX_EVENTS_PER_RECIPIENT + 1).times.map do |seq|
              candidate_event(seq)
            end
          messages = post_signal_payload({ recipient_id: staff.id, events: events })

          expect(response.status).to eq(400)
          expect(messages).to be_empty
        end

        it "rejects a batch with more recipients than the room can hold" do
          room.update!(max_participants: 2)

          messages =
            post_signal_payload(
              {
                messages: [
                  { recipient_id: staff.id, events: [candidate_event] },
                  { recipient_id: other_participant.id, events: [candidate_event] },
                ],
              },
            )

          expect(response.status).to eq(400)
          expect(messages).to be_empty
        end

        it "rejects a malformed batch wholesale even when other events are valid" do
          messages =
            post_signal_payload(
              {
                messages: [
                  { recipient_id: staff.id, events: [{ type: "offer", sdp: "v=0" }] },
                  { recipient_id: other_participant.id, events: [{ type: "evil" }] },
                ],
              },
            )

          expect(response.status).to eq(400)
          expect(messages).to be_empty
        end

        it "preserves event order within a recipient's batch" do
          messages =
            post_signal_payload(
              {
                recipient_id: staff.id,
                events: [{ type: "offer", sdp: "v=0" }, candidate_event(1), candidate_event(2)],
              },
            )

          expect(response.status).to eq(204)
          expect(messages.size).to eq(1)

          events = messages.first.data[:events]
          expect(events.map { |event| event[:type] }).to eq(%w[offer candidate candidate])
          expect(events.last[:candidate][:candidate]).to include("candidate:2")
        end

        it "publishes one envelope per recipient, not per event" do
          messages =
            post_signal_payload(
              {
                messages: [
                  {
                    recipient_id: staff.id,
                    events: [{ type: "offer", sdp: "v=0" }, candidate_event(1)],
                  },
                  {
                    recipient_id: other_participant.id,
                    events: [{ type: "offer", sdp: "v=0" }, candidate_event(2)],
                  },
                ],
              },
            )

          expect(response.status).to eq(204)
          expect(messages.size).to eq(2)
          expect(messages.map(&:user_ids)).to contain_exactly([staff.id], [other_participant.id])
          expect(messages.map { |message| message.data[:events].size }).to eq([2, 2])
        end
      end

      describe "backlog" do
        before do
          sign_in(user)
          @participant_session_id = establish_presence!(room, user)
          establish_presence!(room, staff)
        end

        it "publishes signals on a dedicated channel with a short-lived backlog" do
          publishes = []
          allow(MessageBus).to receive(
            :publish,
          ).and_wrap_original do |original, channel, data, opts|
            publishes << { channel: channel, max_backlog_age: opts&.dig(:max_backlog_age) }
            original.call(channel, data, opts)
          end

          post "/live/rooms/#{room.id}/signal.json",
               params: {
                 payload: {
                   recipient_id: staff.id,
                   events: [{ type: "offer", sdp: "v=0" }],
                 },
                 participant_session_id: @participant_session_id,
               },
               as: :json

          expect(response.status).to eq(204)
          expect(publishes).to contain_exactly(
            {
              channel: Live.room_signal_channel(room.id),
              max_backlog_age: Live::SIGNAL_BACKLOG_AGE,
            },
          )
        end
      end

      describe "stored size" do
        before do
          sign_in(user)
          @participant_session_id = establish_presence!(room, user)
          establish_presence!(room, staff)
        end

        def post_offers(sdps)
          MessageBus.track_publish(Live.room_signal_channel(room.id)) do
            post "/live/rooms/#{room.id}/signal.json",
                 params: {
                   payload: {
                     recipient_id: staff.id,
                     events: sdps.map { |sdp| { type: "offer", sdp: sdp } },
                   },
                   participant_session_id: @participant_session_id,
                 },
                 as: :json
          end
        end

        it "counts an sdp by its JSON-encoded size" do
          # Each control character takes six bytes once escaped.
          sdp = "\u0001" * (Live::SignalValidator::MAX_SDP_BYTES / 4)

          messages = post_offers([sdp])

          expect(response.status).to eq(400)
          expect(messages).to be_empty
        end

        it "rejects a recipient batch larger than one stored envelope may be" do
          sdp = "a" * (Live::SignalValidator::MAX_SDP_BYTES - 100)

          messages = post_offers([sdp] * 3)

          expect(response.status).to eq(400)
          expect(messages).to be_empty
        end
      end

      describe "rate limits" do
        before do
          RateLimiter.enable
          sign_in(user)
          @participant_session_id = establish_presence!(room, user)
        end

        def candidate_event(seq = 1)
          {
            type: "candidate",
            candidate: {
              candidate: "candidate:#{seq} 1 udp 2122260223 10.0.0.1 8998 typ host",
            },
          }
        end

        # Recipients only need a live participant session for the relay to
        # deliver; real User records are not required.
        def recipient_sessions!(count)
          (1..count).map do |i|
            fake_id = 100_000 + i
            Live::ParticipantTracker.create_participant_session!(room.id, fake_id)
            fake_id
          end
        end

        def post_burst(recipient_ids, events_per_recipient)
          MessageBus.track_publish(Live.room_signal_channel(room.id)) do
            post "/live/rooms/#{room.id}/signal.json",
                 params: {
                   payload: {
                     messages:
                       recipient_ids.map do |recipient_id|
                         { recipient_id: recipient_id, events: events_per_recipient }
                       end,
                   },
                   participant_session_id: @participant_session_id,
                 },
                 as: :json
          end
        end

        it "accepts a full 50-person room trickle ICE burst without 429" do
          recipient_ids = recipient_sessions!(49)

          # The representative burst: one offer plus three 5-candidate batches to
          # every peer in the room, followed by a straggler candidate round.
          connect_events =
            [{ type: "offer", sdp: "v=0" }] + 15.times.map { |seq| candidate_event(seq) }
          messages = post_burst(recipient_ids, connect_events)

          expect(response.status).to eq(204)
          expect(messages.size).to eq(49)

          post_burst(recipient_ids, 5.times.map { |seq| candidate_event(seq) })
          expect(response.status).to eq(204)
        end

        it "accepts a full mesh room join burst from a client with many addresses" do
          recipient_ids = recipient_sessions!(49)
          # A browser offer runs to a few hundred CRLF-terminated lines.
          sdp = 200.times.map { |line| "a=attribute-#{line}:#{"x" * 20}\r\n" }.join
          candidates =
            19.times.map do |seq|
              {
                type: "candidate",
                candidate: {
                  candidate:
                    "candidate:#{seq} 1 udp 2122260223 2001:db8::#{seq} 50000 typ host generation 0 ufrag abcd network-id #{seq}",
                  sdpMid: "0",
                  sdpMLineIndex: 0,
                  usernameFragment: "abcd",
                },
              }
            end

          messages = post_burst(recipient_ids, [{ type: "offer", sdp: sdp }] + candidates)

          expect(response.status).to eq(204)
          expect(messages.size).to eq(49)
        end

        it "rejects sustained signaling before any MessageBus work happens" do
          recipient_ids = recipient_sessions!(49)
          max_events =
            Live::SignalValidator::MAX_EVENTS_PER_RECIPIENT.times.map { |seq| candidate_event(seq) }

          4.times do
            post_burst(recipient_ids, max_events)
            expect(response.status).to eq(204)
          end

          messages = post_burst(recipient_ids, max_events)

          expect(response.status).to eq(429)
          expect(messages).to be_empty
        end

        it "limits the bytes one user can signal per minute" do
          stub_const(Live::RoomsController, :SIGNAL_BYTES_PER_USER_PER_MINUTE, 10_000) do
            recipient_ids = recipient_sessions!(1)
            offer = [{ type: "offer", sdp: "a" * 6_000 }]

            post_burst(recipient_ids, offer)
            expect(response.status).to eq(204)

            messages = post_burst(recipient_ids, offer)

            expect(response.status).to eq(429)
            expect(messages).to be_empty
          end
        end

        it "limits a room's aggregate signaling across users" do
          stub_const(Live::RoomsController, :SIGNAL_EVENTS_PER_ROOM_PER_MINUTE, 40) do
            staff_session_id = establish_presence!(room, staff)
            recipient_sessions!(1)

            post "/live/rooms/#{room.id}/signal.json",
                 params: {
                   payload: {
                     recipient_id: 100_001,
                     events: 25.times.map { |seq| candidate_event(seq) },
                   },
                   participant_session_id: @participant_session_id,
                 },
                 as: :json
            expect(response.status).to eq(204)

            sign_in(staff)
            messages =
              MessageBus.track_publish(Live.room_signal_channel(room.id)) do
                post "/live/rooms/#{room.id}/signal.json",
                     params: {
                       payload: {
                         recipient_id: 100_001,
                         events: 25.times.map { |seq| candidate_event(seq) },
                       },
                       participant_session_id: staff_session_id,
                     },
                     as: :json
              end

            expect(response.status).to eq(429)
            expect(messages).to be_empty
          end
        end

        it "rate limits repeated invalid-session attempts" do
          sign_in(other_participant)

          30.times do
            post "/live/rooms/#{room.id}/signal.json",
                 params: {
                   payload: {
                     recipient_id: user.id,
                     events: [candidate_event],
                   },
                 },
                 as: :json
            expect(response.status).to eq(403)
          end

          post "/live/rooms/#{room.id}/signal.json",
               params: {
                 payload: {
                   recipient_id: user.id,
                   events: [candidate_event],
                 },
               },
               as: :json

          expect(response.status).to eq(429)
        end
      end

      describe "participant session enforcement" do
        def post_signal(sender_room, session_id, recipient:)
          post "/live/rooms/#{sender_room.id}/signal.json",
               params: {
                 payload: {
                   type: "offer",
                   sdp: "v=0",
                   recipient_id: recipient.id,
                 },
                 participant_session_id: session_id,
               }
        end

        it "relays a valid-session offer even when the sender's roster broadcast is still in flight" do
          # The recipient is present; the sender joined but no participants
          # broadcast has been observed yet — the session alone must authorize the
          # early offer.
          sign_in(user)
          establish_presence!(room, other_participant)
          post "/live/rooms/#{room.id}/join.json"
          session_id = response.parsed_body["participant_session_id"]

          messages =
            MessageBus.track_publish(Live.room_signal_channel(room.id)) do
              post_signal(room, session_id, recipient: other_participant)
            end

          expect(response.status).to eq(204)
          expect(messages.size).to eq(1)
          expect(messages.first.user_ids).to eq([other_participant.id])
        end

        it "rejects a signal from a room-eligible user without a participant session" do
          sign_in(user)
          establish_presence!(room, other_participant)

          messages =
            MessageBus.track_publish(Live.room_signal_channel(room.id)) do
              post_signal(room, nil, recipient: other_participant)
            end

          expect(response.status).to eq(403)
          expect(messages).to be_empty
        end

        it "rejects a pre-leave session after the user rejoined" do
          sign_in(user)
          establish_presence!(room, other_participant)

          post "/live/rooms/#{room.id}/join.json"
          stale_session_id = response.parsed_body["participant_session_id"]

          delete "/live/rooms/#{room.id}/leave.json"
          post "/live/rooms/#{room.id}/join.json"

          messages =
            MessageBus.track_publish(Live.room_signal_channel(room.id)) do
              post_signal(room, stale_session_id, recipient: other_participant)
            end

          expect(response.status).to eq(403)
          expect(messages).to be_empty
        end

        it "revokes signaling authority when the user is kicked" do
          sign_in(user)
          establish_presence!(room, other_participant)
          post "/live/rooms/#{room.id}/join.json"
          session_id = response.parsed_body["participant_session_id"]

          sign_in(staff)
          delete "/live/rooms/#{room.id}/kick.json", params: { user_id: user.id }

          sign_in(user)
          messages =
            MessageBus.track_publish(Live.room_signal_channel(room.id)) do
              post_signal(room, session_id, recipient: other_participant)
            end

          expect(response.status).to eq(403)
          expect(messages).to be_empty
        end

        it "discards messages to recipients without a live session and delivers the rest" do
          sign_in(user)
          session_id = establish_presence!(room, user)
          establish_presence!(room, staff)

          messages =
            MessageBus.track_publish(Live.room_signal_channel(room.id)) do
              post "/live/rooms/#{room.id}/signal.json",
                   params: {
                     payload: {
                       messages: [
                         { recipient_id: staff.id, events: [{ type: "offer", sdp: "v=0" }] },
                         {
                           recipient_id: other_participant.id,
                           events: [{ type: "offer", sdp: "v=0" }],
                         },
                       ],
                     },
                     participant_session_id: session_id,
                   }
            end

          expect(response.status).to eq(204)
          expect(messages.size).to eq(1)
          expect(messages.first.user_ids).to eq([staff.id])
        end

        it "discards a queued offer to a recipient who left the room" do
          sign_in(other_participant)
          session_id = establish_presence!(room, other_participant)
          establish_presence!(room, user)

          sign_in(user)
          delete "/live/rooms/#{room.id}/leave.json"

          sign_in(other_participant)
          messages =
            MessageBus.track_publish(Live.room_signal_channel(room.id)) do
              post_signal(room, session_id, recipient: user)
            end

          expect(response.status).to eq(204)
          expect(messages).to be_empty
        end
      end
    end

    context "with LiveKit support" do
      include_context "with LiveKit support"

      before { sign_in(user) }

      it "rejects signaling in a livekit-pinned room" do
        configure_livekit!
        post "/live/rooms/#{room.id}/join.json"
        participant_session_id = response.parsed_body["participant_session_id"]

        post "/live/rooms/#{room.id}/signal.json",
             params: {
               payload: {
                 recipient_id: other_user.id,
                 type: "offer",
                 sdp: "sdp",
               },
               participant_session_id: participant_session_id,
             }

        expect(response.status).to eq(422)
        expect(response.parsed_body["errors"]).to include(
          I18n.t("live.errors.livekit_no_signaling"),
        )
      end

      it "still relays signals in a mesh room" do
        Live::ParticipantTracker.add(room.id, other_user.id)
        Live::ParticipantTracker.create_participant_session!(room.id, other_user.id)
        post "/live/rooms/#{room.id}/join.json"
        participant_session_id = response.parsed_body["participant_session_id"]

        messages =
          MessageBus.track_publish(Live.room_signal_channel(room.id)) do
            post "/live/rooms/#{room.id}/signal.json",
                 params: {
                   payload: {
                     recipient_id: other_user.id,
                     type: "offer",
                     sdp: "sdp",
                   },
                   participant_session_id: participant_session_id,
                 }
          end

        expect(response.status).to eq(204)
        expect(messages.map(&:user_ids)).to eq([[other_user.id]])
      end
    end
  end

  describe "#chat_session" do
    include_context "with public and private rooms"

    include_context "with a chat channel linked to the room"

    it "returns the channel and an empty session before any chat" do
      sign_in(user)
      join_room!(user)

      get "/live/rooms/#{room.id}/chat_session.json"

      expect(response.status).to eq(200)
      expect(response.parsed_body["channel_id"]).to eq(channel.id)
      expect(response.parsed_body["thread_id"]).to be_nil
    end

    it "returns 403 when chat is disabled site-wide" do
      SiteSetting.chat_enabled = false
      sign_in(user)
      join_room!(user)

      get "/live/rooms/#{room.id}/chat_session.json"

      expect(response.status).to eq(403)
    end

    it "returns 403 when the room has no linked channel" do
      room.update!(chat_channel_id: nil)
      sign_in(user)
      join_room!(user)

      get "/live/rooms/#{room.id}/chat_session.json"

      expect(response.status).to eq(403)
    end

    it "returns 403 when signed in but not present in the live room" do
      sign_in(user)

      get "/live/rooms/#{room.id}/chat_session.json"

      expect(response.status).to eq(403)
    end

    it "requires authentication" do
      get "/live/rooms/#{room.id}/chat_session.json"

      expect(response.status).to eq(403)
    end
  end

  describe "#ensure_chat_session" do
    include_context "with public and private rooms"

    include_context "with a chat channel linked to the room"

    it "requires authentication" do
      post "/live/rooms/#{room.id}/chat_session.json"

      expect(response.status).to eq(403)
    end

    it "returns 403 with the room's own message when signed in but not present" do
      sign_in(user)

      post "/live/rooms/#{room.id}/chat_session.json"

      expect(response.status).to eq(403)
      expect(response.parsed_body["errors"]).to include(
        I18n.t("live.errors.chat_requires_presence"),
      )
    end

    it "follows the caller on the channel without creating a thread" do
      sign_in(user)
      join_room!(user)

      post "/live/rooms/#{room.id}/chat_session.json"

      expect(response.status).to eq(200)
      expect(response.parsed_body["channel_id"]).to eq(channel.id)
      expect(response.parsed_body["thread_id"]).to be_nil
      expect(Chat::Thread.where(channel_id: channel.id).count).to eq(0)

      # Followed, so chat's own message endpoints accept the user's posts.
      membership = channel.membership_for(user)
      expect(membership).to be_present
      expect(membership.following).to eq(true)
    end
  end

  describe "#chat_message" do
    include_context "with public and private rooms"

    include_context "with a chat channel linked to the room"

    it "accepts attachments without text and returns the accepted message ID" do
      SiteSetting.chat_allow_uploads = true
      upload = Fabricate(:upload, user: user)
      sign_in(user)
      join_room!(user)

      post "/live/rooms/#{room.id}/chat_message.json", params: { upload_ids: [upload.id] }

      expect(response.status).to eq(200)
      thread = Chat::Thread.find(response.parsed_body["thread_id"])
      expect(response.parsed_body["message_id"]).to eq(thread.original_message_id)
      expect(thread.original_message.uploads).to contain_exactly(upload)
    end

    it "rejects requests without content instead of creating an automatic opener" do
      sign_in(user)
      join_room!(user)

      post "/live/rooms/#{room.id}/chat_message.json", params: { message: " " }

      expect(response.status).to eq(422)
      expect(channel.chat_messages).to be_empty
    end

    it "requires authentication" do
      post "/live/rooms/#{room.id}/chat_message.json", params: { message: "hi" }

      expect(response.status).to eq(403)
    end

    it "returns 403 with the room's own message when signed in but not present" do
      sign_in(user)

      post "/live/rooms/#{room.id}/chat_message.json", params: { message: "hi" }

      expect(response.status).to eq(403)
      expect(response.parsed_body["errors"]).to include(
        I18n.t("live.errors.chat_requires_presence"),
      )
    end

    it "opens a thread rooted on the message and exposes it via GET" do
      sign_in(user)
      join_room!(user)

      post "/live/rooms/#{room.id}/chat_message.json", params: { message: "hello everyone" }

      expect(response.status).to eq(200)
      thread_id = response.parsed_body["thread_id"]
      expect(thread_id).to be_present

      thread = Chat::Thread.find(thread_id)
      expect(thread.channel_id).to eq(channel.id)
      expect(thread.original_message.message).to eq("In ##{room.slug}::room - hello everyone")
      expect(thread.original_message.user_id).to eq(user.id)

      get "/live/rooms/#{room.id}/chat_session.json"
      expect(response.parsed_body["thread_id"]).to eq(thread_id)
    end

    it "delivers a racing message to the live thread instead of a new one" do
      sign_in(user)
      join_room!(user)
      post "/live/rooms/#{room.id}/chat_message.json", params: { message: "first" }
      thread_id = response.parsed_body["thread_id"]

      sign_in(other_participant)
      join_room!(other_participant)
      post "/live/rooms/#{room.id}/chat_message.json", params: { message: "second" }

      expect(response.parsed_body["thread_id"]).to eq(thread_id)
      expect(Chat::Thread.find(thread_id).replies.last.message).to eq("second")
    end

    it "does not bypass chat's per-user flood limit" do
      RateLimiter.enable
      SiteSetting.chat_allowed_messages_for_other_trust_levels = 1
      sign_in(user)
      join_room!(user)

      post "/live/rooms/#{room.id}/chat_message.json", params: { message: "one" }
      expect(response.status).to eq(200)

      # A second message within the window would be free if this endpoint
      # skipped chat's limiter; it must be capped like normal chat.
      post "/live/rooms/#{room.id}/chat_message.json", params: { message: "two" }
      expect(response.status).to eq(429)
    end

    it "surfaces the chat plugin's rejection reason as a 422, not a generic 403" do
      channel.update!(threading_enabled: false)
      sign_in(user)
      join_room!(user)

      post "/live/rooms/#{room.id}/chat_message.json", params: { message: "hello" }

      expect(response.status).to eq(422)
      expect(response.parsed_body["errors"].join).to match(/threading/i)
    end
  end

  describe "#livekit_token" do
    context "with LiveKit support" do
      include_context "with LiveKit support"

      before { configure_livekit! }

      it "requires login" do
        Live::ParticipantTracker.pin_transport!(room.id, "livekit")

        post "/live/rooms/#{room.id}/livekit_token.json"

        expect(response.status).to eq(403)
      end

      it "refuses a token for a new participant when the room is full" do
        full_room_participant = Fabricate(:user)
        room.update!(max_participants: 2)
        Live::ParticipantTracker.pin_transport!(room.id, "livekit")
        Live::ParticipantTracker.add(room.id, other_user.id)
        Live::ParticipantTracker.add(room.id, full_room_participant.id)
        sign_in(user)

        post "/live/rooms/#{room.id}/livekit_token.json"

        expect(response.status).to eq(422)
        expect(response.parsed_body["errors"]).to include(I18n.t("live.errors.room_full"))
        expect(response.parsed_body).not_to have_key("token")
        expect(Live::ParticipantTracker.user_ids(room.id)).to contain_exactly(
          other_user.id,
          full_room_participant.id,
        )
      end

      it "reissues a token, re-adds lapsed presence, and mints a fresh participant session" do
        sign_in(user)
        Live::ParticipantTracker.pin_transport!(room.id, "livekit")

        post "/live/rooms/#{room.id}/livekit_token.json"

        expect(response.status).to eq(200)
        expect(response.parsed_body["url"]).to eq("wss://livekit.example.com")
        expect(response.parsed_body["token"]).to be_present
        expect(Live::ParticipantTracker.user_ids(room.id)).to include(user.id)
        expect(
          Live::ParticipantTracker.valid_participant_session?(
            room.id,
            user.id,
            response.parsed_body["participant_session_id"],
          ),
        ).to eq(true)
      end

      it "re-establishes presence even for a user who recently left" do
        sign_in(user)
        Live::ParticipantTracker.pin_transport!(room.id, "livekit")
        Live::ParticipantTracker.mark_left(room.id, user.id)

        post "/live/rooms/#{room.id}/livekit_token.json"

        expect(response.status).to eq(200)
        expect(Live::ParticipantTracker.user_ids(room.id)).to include(user.id)
        expect(Live::ParticipantTracker.recently_left?(room.id, user.id)).to eq(false)
      end

      it "returns 410 when the room instance ended or runs on mesh" do
        sign_in(user)

        post "/live/rooms/#{room.id}/livekit_token.json"
        expect(response.status).to eq(410)

        Live::ParticipantTracker.pin_transport!(room.id, "mesh")
        post "/live/rooms/#{room.id}/livekit_token.json"
        expect(response.status).to eq(410)
      end

      it "returns 503 when the pinned room's token cannot be minted" do
        sign_in(user)
        Live::ParticipantTracker.pin_transport!(room.id, "livekit")
        SiteSetting.live_livekit_api_secret = ""

        post "/live/rooms/#{room.id}/livekit_token.json"

        expect(response.status).to eq(503)
      end

      it "rate limits repeated mints" do
        RateLimiter.enable
        sign_in(user)
        Live::ParticipantTracker.pin_transport!(room.id, "livekit")

        10.times do
          post "/live/rooms/#{room.id}/livekit_token.json"
          expect(response.status).to eq(200)
        end

        post "/live/rooms/#{room.id}/livekit_token.json"
        expect(response.status).to eq(429)
      end
    end

    context "with a listener in a stage room" do
      include_context "with a listener in a stage room"

      context "when an invited listener's presence has lapsed" do
        before do
          Live::ParticipantTracker.set_speak_invitation(room.id, listener.id, inviter: room_owner)
          Live::ParticipantTracker.expire_presence(room.id, listener.id)
          sign_in(listener)
        end

        it "drops the invitation when a LiveKit token request resumes presence" do
          SiteSetting.live_livekit_url = "wss://livekit.example.com"
          SiteSetting.live_livekit_api_key = "lk_api_key"
          SiteSetting.live_livekit_api_secret = "lk_api_secret"
          SiteSetting.live_livekit_room_policy = "all_rooms"
          Live::ParticipantTracker.pin_transport!(room.id, "livekit")

          post "/live/rooms/#{room.id}/livekit_token.json"

          expect(response.status).to eq(200)
          expect(Live::ParticipantTracker.user_ids(room.id)).to include(listener.id)
          expect(Live::ParticipantTracker.speak_invitation(room.id, listener.id)).to be_nil
        end
      end
    end
  end

  describe "#start_recording" do
    include_context "with a recordable LiveKit call"

    it "starts a recording and returns its room-wide status to a room manager" do
      sign_in(creator)
      stub_start

      post "/live/rooms/#{room.id}/recording.json"

      expect(response.status).to eq(200)
      expect(response.parsed_body["recording"]["started_by"]["id"]).to eq(creator.id)
      expect(Live::RecordingManager.status(room.id)).to be_present
    end

    it "rejects a participant who cannot manage the room" do
      sign_in(participant)
      stub = stub_start

      post "/live/rooms/#{room.id}/recording.json"

      expect(response.status).to eq(403)
      expect(stub).not_to have_been_requested
    end

    it "rejects the request when recordings are disabled" do
      sign_in(creator)
      SiteSetting.live_livekit_recording_enabled = false

      post "/live/rooms/#{room.id}/recording.json"

      expect(response.status).to eq(422)
      expect(response.parsed_body["errors"]).to include(I18n.t("live.errors.recording_unavailable"))
    end

    it "rejects the request for a mesh call" do
      sign_in(creator)
      Live::ParticipantTracker.clear_transport_pin(room.id)
      Live::ParticipantTracker.pin_transport!(room.id, "mesh")

      post "/live/rooms/#{room.id}/recording.json"

      expect(response.status).to eq(422)
    end

    it "returns 422 when the egress fails to start" do
      sign_in(creator)
      stub_request(
        :post,
        "https://livekit.example.com/twirp/livekit.Egress/StartRoomCompositeEgress",
      ).to_return(status: 500, body: "boom")

      post "/live/rooms/#{room.id}/recording.json"

      expect(response.status).to eq(422)
      expect(Live::RecordingManager.status(room.id)).to be_nil
    end
  end

  describe "#stop_recording" do
    include_context "with a recordable LiveKit call"

    before do
      sign_in(creator)
      stub_start
      post "/live/rooms/#{room.id}/recording.json"
    end

    it "stops the recording for a room manager" do
      stub_stop

      delete "/live/rooms/#{room.id}/recording.json"

      expect(response.status).to eq(204)
      expect(Live::RecordingManager.status(room.id)).to be_nil
    end

    it "rejects a participant who cannot manage the room" do
      sign_in(participant)
      stub = stub_stop

      delete "/live/rooms/#{room.id}/recording.json"

      expect(response.status).to eq(403)
      expect(stub).not_to have_been_requested
      expect(Live::RecordingManager.status(room.id)).to be_present
    end

    it "returns 422 when nothing is being recorded" do
      stub_stop
      delete "/live/rooms/#{room.id}/recording.json"

      delete "/live/rooms/#{room.id}/recording.json"

      expect(response.status).to eq(422)
      expect(response.parsed_body["errors"]).to include(I18n.t("live.errors.recording_not_active"))
    end
  end

  describe "#invite_agent" do
    include_context "with an agent-enabled call"

    it "dispatches the chosen agent for an admin" do
      sign_in(admin)

      post "/live/rooms/#{room.id}/invite_agent.json", params: { agent_name: "assistant" }

      expect(response.status).to eq(201)
      expect(response.parsed_body).to eq("dispatch_id" => "AD_test")
      expect(
        @dispatch.with(body: hash_including("agent_name" => "assistant")),
      ).to have_been_requested.once
    end

    it "rejects missing, blank, oversized, and non-string names" do
      sign_in(admin)
      [nil, " ", "a" * 257, ["assistant"]].each do |name|
        post "/live/rooms/#{room.id}/invite_agent.json", params: { agent_name: name }
        expect(response.status).to eq(400)
      end
      expect(@dispatch).not_to have_been_requested
    end

    it "rejects users outside the invite groups" do
      [user, moderator].each do |actor|
        sign_in(actor)
        post "/live/rooms/#{room.id}/invite_agent.json", params: { agent_name: "assistant" }
        expect(response.status).to eq(403)
      end
      expect(@dispatch).not_to have_been_requested
    end

    it "dispatches for a non-admin in the invite groups" do
      SiteSetting.live_livekit_agent_invite_allowed_groups =
        "#{Group::AUTO_GROUPS[:admins]}|#{Group::AUTO_GROUPS[:moderators]}"
      sign_in(moderator)

      post "/live/rooms/#{room.id}/invite_agent.json", params: { agent_name: "assistant" }

      expect(response.status).to eq(201)
      expect(@dispatch).to have_been_requested.once
    end

    it "rejects invitations when disabled or the bot no longer exists" do
      sign_in(admin)
      SiteSetting.live_livekit_agent_enabled = false
      post "/live/rooms/#{room.id}/invite_agent.json", params: { agent_name: "assistant" }
      expect(response.status).to eq(403)

      SiteSetting.live_livekit_agent_enabled = true
      Live::AgentBot.user.delete
      post "/live/rooms/#{room.id}/invite_agent.json", params: { agent_name: "assistant" }
      expect(response.status).to eq(403)
      expect(@dispatch).not_to have_been_requested
    end

    it "rejects a private room even for admins" do
      sign_in(admin)
      room.update!(public: false)

      post "/live/rooms/#{room.id}/invite_agent.json", params: { agent_name: "assistant" }

      expect(response.status).to eq(403)
      expect(@dispatch).not_to have_been_requested
    end

    it "reports a provider failure" do
      sign_in(admin)
      stub_request(
        :post,
        "https://test.livekit.cloud/twirp/livekit.AgentDispatchService/CreateDispatch",
      ).to_return(status: 503)

      post "/live/rooms/#{room.id}/invite_agent.json", params: { agent_name: "assistant" }

      expect(response.status).to eq(503)
    end
  end

  describe "#flag" do
    fab!(:flagger) { Fabricate(:user, trust_level: TrustLevel[2]) }
    fab!(:flagged_user) { Fabricate(:user, trust_level: TrustLevel[2]) }
    fab!(:room) { Fabricate(:live_room, public: true) }

    fab!(:session) { Fabricate(:live_session, room: room, user: flagged_user, left_at: nil) }

    before do
      SiteSetting.live_enabled = true
      SiteSetting.live_allowed_groups =
        "#{Group::AUTO_GROUPS[:anonymous_users]}|#{Group::AUTO_GROUPS[:logged_in_users]}"
      Group.refresh_automatic_groups!
    end

    let(:params) do
      {
        user_id: flagged_user.id,
        flag_type_id: ReviewableScore.types[:notify_moderators],
        message: "This participant is being disruptive on the call.",
      }
    end

    it "requires the user to be logged in" do
      post "/live/rooms/#{room.id}/flag.json", params: params

      expect(response.status).to eq(403)
    end

    it "creates a reviewable targeting the user's session and a companion PM to moderators" do
      sign_in(flagger)

      expect { post "/live/rooms/#{room.id}/flag.json", params: params }.to change {
        ReviewableLiveUser.count
      }.by(1).and change { Topic.private_messages.count }.by(1)

      expect(response.status).to eq(200)

      reviewable = ReviewableLiveUser.last
      expect(reviewable.target).to eq(session)
      expect(reviewable.target_created_by).to eq(flagged_user)
      expect(reviewable.created_by).to eq(flagger)
      expect(reviewable.payload["message"]).to eq(params[:message])
      expect(reviewable.payload["room_id"]).to eq(room.id)

      pm = Topic.private_messages.last
      expect(pm.subtype).to eq(TopicSubtype.notify_moderators)
      expect(pm.first_post.raw).to include(params[:message])
      expect(reviewable.reviewable_scores.first.meta_topic_id).to eq(pm.id)
    end

    it "rejects flag types other than notify_moderators" do
      sign_in(flagger)

      post "/live/rooms/#{room.id}/flag.json",
           params: params.merge(flag_type_id: ReviewableScore.types[:spam])

      expect(response.status).to eq(400)
      expect(ReviewableLiveUser.count).to eq(0)
    end

    it "rejects a flag without a message" do
      sign_in(flagger)

      post "/live/rooms/#{room.id}/flag.json", params: params.merge(message: "")

      expect(response.status).to eq(400)
      expect(ReviewableLiveUser.count).to eq(0)
    end

    it "rejects flagging yourself" do
      sign_in(flagger)

      post "/live/rooms/#{room.id}/flag.json", params: params.merge(user_id: flagger.id)

      expect(response.status).to eq(403)
    end

    it "rejects flagging a user who never joined the room" do
      other_room = Fabricate(:live_room, public: true)
      sign_in(flagger)

      post "/live/rooms/#{other_room.id}/flag.json", params: params

      expect(response.status).to eq(422)
      expect(response.parsed_body["errors"]).to include(
        I18n.t("live.errors.flag_target_never_joined"),
      )
    end

    it "rejects a second flag while the flagger already has a pending one" do
      sign_in(flagger)

      post "/live/rooms/#{room.id}/flag.json", params: params
      expect(response.status).to eq(200)

      post "/live/rooms/#{room.id}/flag.json", params: params

      expect(response.status).to eq(422)
      expect(response.parsed_body["errors"]).to include(I18n.t("live.errors.flag_already_handled"))
      expect(ReviewableLiveUser.count).to eq(1)
    end

    it "lets another user add a score to the existing reviewable" do
      other_flagger = Fabricate(:user, trust_level: TrustLevel[2])
      sign_in(flagger)
      post "/live/rooms/#{room.id}/flag.json", params: params

      sign_in(other_flagger)
      post "/live/rooms/#{room.id}/flag.json", params: params

      expect(response.status).to eq(200)
      expect(ReviewableLiveUser.count).to eq(1)
      expect(ReviewableLiveUser.last.reviewable_scores.map(&:user_id)).to contain_exactly(
        flagger.id,
        other_flagger.id,
      )
    end

    it "rejects flagging in a private room the flagger cannot join" do
      private_room = Fabricate(:live_room, public: false)
      Fabricate(:live_session, room: private_room, user: flagged_user, left_at: nil)
      sign_in(flagger)

      post "/live/rooms/#{private_room.id}/flag.json", params: params

      expect(response.status).to eq(403)
      expect(ReviewableLiveUser.count).to eq(0)
    end
  end

  describe "#reaction" do
    fab!(:room_owner) { Fabricate(:user, trust_level: TrustLevel[2]) }
    fab!(:participant) { Fabricate(:user, trust_level: TrustLevel[2]) }
    fab!(:other_participant) { Fabricate(:user, trust_level: TrustLevel[2]) }
    fab!(:outsider) { Fabricate(:user, trust_level: TrustLevel[2]) }
    fab!(:room) { Fabricate(:live_room, creator: room_owner, public: true) }

    before do
      SiteSetting.live_enabled = true
      SiteSetting.live_allowed_groups = "#{Group::AUTO_GROUPS[:logged_in_users]}"
      SiteSetting.discourse_reactions_enabled = true
      SiteSetting.discourse_reactions_reaction_for_like = "heart"
      SiteSetting.discourse_reactions_enabled_reactions = "clap|tada"

      Live::ParticipantTracker.add(room.id, participant.id)
      Live::ParticipantTracker.add(room.id, other_participant.id)
      @session_id = Live::ParticipantTracker.create_participant_session!(room.id, participant.id)
    end

    after { Live::ParticipantTracker.clear(room.id) }

    it "broadcasts the reaction to everyone in the call" do
      sign_in(participant)

      messages =
        MessageBus.track_publish(Live.room_channel(room.id)) do
          post "/live/rooms/#{room.id}/reaction.json",
               params: {
                 emoji: "clap",
                 participant_session_id: @session_id,
               }
        end

      expect(response.status).to eq(204)
      expect(messages.size).to eq(1)
      expect(messages.first.data).to eq(
        type: "reaction",
        room_id: room.id,
        user_id: participant.id,
        username: participant.username,
        emoji: "clap",
      )
      expect(messages.first.user_ids).to contain_exactly(participant.id, other_participant.id)
    end

    it "accepts the main reaction even when it isn't in the enabled list" do
      sign_in(participant)

      post "/live/rooms/#{room.id}/reaction.json",
           params: {
             emoji: "heart",
             participant_session_id: @session_id,
           }

      expect(response.status).to eq(204)
    end

    it "rejects an emoji outside the reaction set without broadcasting" do
      sign_in(participant)

      messages =
        MessageBus.track_publish(Live.room_channel(room.id)) do
          post "/live/rooms/#{room.id}/reaction.json",
               params: {
                 emoji: "poop",
                 participant_session_id: @session_id,
               }
        end

      expect(response.status).to eq(400)
      expect(messages).to be_empty
    end

    it "returns 400 for a non-string emoji when any emoji is allowed" do
      SiteSetting.discourse_reactions_allow_any_emoji = true
      sign_in(participant)

      post "/live/rooms/#{room.id}/reaction.json",
           params: {
             emoji: ["rocket"],
             participant_session_id: @session_id,
           }

      expect(response.status).to eq(400)
    end

    it "counts rejected emoji against the rate limit" do
      RateLimiter.enable
      sign_in(participant)

      Live::RoomsController::REACTIONS_PER_USER.times do
        post "/live/rooms/#{room.id}/reaction.json",
             params: {
               emoji: "poop",
               participant_session_id: @session_id,
             }
      end
      expect(response.status).to eq(400)

      post "/live/rooms/#{room.id}/reaction.json",
           params: {
             emoji: "poop",
             participant_session_id: @session_id,
           }

      expect(response.status).to eq(429)
    end

    it "returns 403 for a user who hasn't joined the call" do
      sign_in(outsider)

      post "/live/rooms/#{room.id}/reaction.json", params: { emoji: "clap" }

      expect(response.status).to eq(403)
    end

    it "rate limits bursts beyond the per-user budget" do
      RateLimiter.enable
      sign_in(participant)

      Live::RoomsController::REACTIONS_PER_USER.times do
        post "/live/rooms/#{room.id}/reaction.json",
             params: {
               emoji: "clap",
               participant_session_id: @session_id,
             }
      end
      expect(response.status).to eq(204)

      post "/live/rooms/#{room.id}/reaction.json",
           params: {
             emoji: "clap",
             participant_session_id: @session_id,
           }

      expect(response.status).to eq(429)
      # The picker stays disabled for exactly this long.
      expect(response.parsed_body.dig("extras", "wait_seconds")).to be_between(1, 10)
    end
  end

  describe "#request_to_speak" do
    context "with a stage room that has a speaker and a moderator" do
      include_context "with a stage room that has a speaker and a moderator"

      it "raises a present stage listener's hand and broadcasts the raise plus the roster" do
        sign_in(listener)

        messages =
          MessageBus.track_publish(Live.room_channel(room.id)) do
            post "/live/rooms/#{room.id}/request_to_speak.json",
                 params: {
                   participant_session_id: @listener_session_id,
                 }
          end

        expect(response.status).to eq(204)

        metadata = Live::ParticipantTracker.get_metadata(room.id, listener.id)
        expect(metadata[:hand_raised_at]).to be_a(Float)

        hand_message = messages.find { |message| message.data[:type] == "hand_raise" }
        expect(hand_message).to be_present
        expect(hand_message.data[:room_id]).to eq(room.id)
        expect(hand_message.data[:user_id]).to eq(listener.id)
        expect(hand_message.data[:raised]).to eq(true)
        expect(hand_message.data[:raised_at]).to eq(metadata[:hand_raised_at])
        expect(hand_message.data[:reason]).to eq("raised")

        expect(messages.find { |message| message.data[:type] == "participants" }).to be_present
      end

      it "keeps the original timestamp and publishes nothing on a repeat request" do
        sign_in(listener)
        post "/live/rooms/#{room.id}/request_to_speak.json",
             params: {
               participant_session_id: @listener_session_id,
             }
        original = Live::ParticipantTracker.get_metadata(room.id, listener.id)[:hand_raised_at]

        messages =
          MessageBus.track_publish(Live.room_channel(room.id)) do
            post "/live/rooms/#{room.id}/request_to_speak.json",
                 params: {
                   participant_session_id: @listener_session_id,
                 }
          end

        expect(response.status).to eq(204)
        expect(Live::ParticipantTracker.get_metadata(room.id, listener.id)[:hand_raised_at]).to eq(
          original,
        )
        expect(messages).to be_empty
      end

      it "returns 403 for a stage speaker, who can already speak" do
        Live::ParticipantTracker.add(room.id, room_speaker.id)
        sign_in(room_speaker)

        post "/live/rooms/#{room.id}/request_to_speak.json"

        expect(response.status).to eq(403)
      end

      it "returns 403 for a room moderator, who can already speak" do
        Live::ParticipantTracker.add(room.id, room_moderator.id)
        sign_in(room_moderator)

        post "/live/rooms/#{room.id}/request_to_speak.json"

        expect(response.status).to eq(403)
      end

      it "returns 403 for an admin, who can already speak" do
        Live::ParticipantTracker.add(room.id, staff.id)
        sign_in(staff)

        post "/live/rooms/#{room.id}/request_to_speak.json"

        expect(response.status).to eq(403)
      end

      it "returns 403 in an open room, where everyone can already speak" do
        room.update!(room_type: Live::Room::ROOM_TYPE_OPEN)
        sign_in(listener)

        post "/live/rooms/#{room.id}/request_to_speak.json"

        expect(response.status).to eq(403)
      end

      it "returns 403 with a session message for a stage listener who is not in the call" do
        # Leaving revokes the participant session, so the retained session id no
        # longer authorizes a hand raise.
        Live::ParticipantTracker.remove(room.id, listener.id)
        sign_in(listener)

        post "/live/rooms/#{room.id}/request_to_speak.json",
             params: {
               participant_session_id: @listener_session_id,
             }

        expect(response.status).to eq(403)
        expect(response.parsed_body["errors"]).to include(
          I18n.t("live.errors.participant_session_required"),
        )
        expect(
          Live::ParticipantTracker.get_metadata(room.id, listener.id)[:hand_raised_at],
        ).to be_nil
      end

      it "requires authentication" do
        post "/live/rooms/#{room.id}/request_to_speak.json"

        expect(response.status).to eq(403)
      end
    end

    context "with a listener in a stage room" do
      include_context "with a listener in a stage room"

      it "rejects hand raises when speak_requests_enabled is false" do
        room.update!(speak_requests_enabled: false)
        sign_in(listener)

        post "/live/rooms/#{room.id}/request_to_speak.json",
             params: {
               participant_session_id: @listener_session_id,
             }

        expect(response.status).to eq(403)
        expect(response.parsed_body["errors"]).to include(
          I18n.t("live.errors.speak_requests_disabled"),
        )
      end

      it "enforces a 30-second cooldown after a moderator dismisses a raised hand" do
        Live::ParticipantTracker.raise_hand(room.id, listener.id)
        sign_in(room_owner)
        delete "/live/rooms/#{room.id}/request_to_speak.json", params: { user_id: listener.id }
        expect(response.status).to eq(204)

        sign_in(listener)
        post "/live/rooms/#{room.id}/request_to_speak.json",
             params: {
               participant_session_id: @listener_session_id,
             }

        expect(response.status).to eq(429)
        expect(
          Live::ParticipantTracker.get_metadata(room.id, listener.id)[:hand_raised_at],
        ).to be_nil
      end

      it "does not enforce a cooldown when the listener withdraws their own hand" do
        Live::ParticipantTracker.raise_hand(room.id, listener.id)
        sign_in(listener)
        delete "/live/rooms/#{room.id}/request_to_speak.json",
               params: {
                 participant_session_id: @listener_session_id,
               }
        expect(response.status).to eq(204)

        post "/live/rooms/#{room.id}/request_to_speak.json",
             params: {
               participant_session_id: @listener_session_id,
             }

        expect(response.status).to eq(204)
        expect(
          Live::ParticipantTracker.get_metadata(room.id, listener.id)[:hand_raised_at],
        ).to be_a(Float)
      end
    end
  end

  describe "#withdraw_request_to_speak" do
    include_context "with a stage room that has a speaker and a moderator"

    it "lowers the caller's raised hand and broadcasts the withdrawal plus the roster" do
      Live::ParticipantTracker.raise_hand(room.id, listener.id)
      sign_in(listener)

      messages =
        MessageBus.track_publish(Live.room_channel(room.id)) do
          delete "/live/rooms/#{room.id}/request_to_speak.json",
                 params: {
                   participant_session_id: @listener_session_id,
                 }
        end

      expect(response.status).to eq(204)
      expect(Live::ParticipantTracker.get_metadata(room.id, listener.id)[:hand_raised_at]).to be_nil

      hand_message = messages.find { |message| message.data[:type] == "hand_raise" }
      expect(hand_message).to be_present
      expect(hand_message.data[:user_id]).to eq(listener.id)
      expect(hand_message.data[:raised]).to eq(false)
      expect(hand_message.data[:reason]).to eq("withdrawn")

      expect(messages.find { |message| message.data[:type] == "participants" }).to be_present
    end

    it "publishes nothing when the caller's hand is not raised" do
      sign_in(listener)

      messages =
        MessageBus.track_publish(Live.room_channel(room.id)) do
          delete "/live/rooms/#{room.id}/request_to_speak.json",
                 params: {
                   participant_session_id: @listener_session_id,
                 }
        end

      expect(response.status).to eq(204)
      expect(messages).to be_empty
    end

    it "lets the room creator dismiss another participant's raised hand" do
      Live::ParticipantTracker.raise_hand(room.id, listener.id)
      sign_in(room_owner)

      messages =
        MessageBus.track_publish(Live.room_channel(room.id)) do
          delete "/live/rooms/#{room.id}/request_to_speak.json", params: { user_id: listener.id }
        end

      expect(response.status).to eq(204)
      expect(Live::ParticipantTracker.get_metadata(room.id, listener.id)[:hand_raised_at]).to be_nil

      hand_message = messages.find { |message| message.data[:type] == "hand_raise" }
      expect(hand_message).to be_present
      expect(hand_message.data[:user_id]).to eq(listener.id)
      expect(hand_message.data[:raised]).to eq(false)
      expect(hand_message.data[:reason]).to eq("dismissed")
    end

    it "lets site staff dismiss another participant's raised hand" do
      Live::ParticipantTracker.raise_hand(room.id, listener.id)
      sign_in(staff)

      delete "/live/rooms/#{room.id}/request_to_speak.json", params: { user_id: listener.id }

      expect(response.status).to eq(204)
      expect(Live::ParticipantTracker.get_metadata(room.id, listener.id)[:hand_raised_at]).to be_nil
    end

    it "returns 403 when a plain participant tries to dismiss someone else's hand" do
      Live::ParticipantTracker.raise_hand(room.id, listener.id)
      Live::ParticipantTracker.add(room.id, other_listener.id)
      sign_in(other_listener)

      delete "/live/rooms/#{room.id}/request_to_speak.json", params: { user_id: listener.id }

      expect(response.status).to eq(403)
      expect(Live::ParticipantTracker.get_metadata(room.id, listener.id)[:hand_raised_at]).to be_a(
        Float,
      )
    end
  end

  describe "#invite_to_speak" do
    include_context "with a listener in a stage room"

    it "still allows moderator invitations when speak requests are paused" do
      room.update!(speak_requests_enabled: false)
      sign_in(room_owner)

      post "/live/rooms/#{room.id}/invite_to_speak.json", params: { user_id: listener.id }
      expect(response.status).to eq(204)
    end
  end

  describe "#withdraw_speak_invitation" do
    include_context "with a listener in a stage room"

    it "lets the listener decline their own invitation" do
      Live::ParticipantTracker.set_speak_invitation(room.id, listener.id, inviter: room_owner)
      sign_in(listener)

      messages =
        MessageBus.track_publish(Live.room_channel(room.id)) do
          delete "/live/rooms/#{room.id}/invite_to_speak.json",
                 params: {
                   participant_session_id: @listener_session_id,
                 }
        end

      expect(response.status).to eq(204)
      expect(Live::ParticipantTracker.speak_invitation(room.id, listener.id)).to be_nil
      msg = messages.find { |m| m.data[:type] == "speak_invitation" }
      expect(msg.data[:invited]).to eq(false)
      expect(msg.data[:reason]).to eq("declined")
    end

    it "lets a moderator withdraw an invitation" do
      Live::ParticipantTracker.set_speak_invitation(room.id, listener.id, inviter: room_owner)
      sign_in(room_owner)

      messages =
        MessageBus.track_publish(Live.room_channel(room.id)) do
          delete "/live/rooms/#{room.id}/invite_to_speak.json", params: { user_id: listener.id }
        end

      expect(response.status).to eq(204)
      msg = messages.find { |m| m.data[:type] == "speak_invitation" }
      expect(msg.data[:invited]).to eq(false)
      expect(msg.data[:reason]).to eq("withdrawn")
    end
  end

  describe "#accept_speak_invitation" do
    include_context "with a listener in a stage room"

    it "blocks accepting an invitation without a pending invite to prevent self-promotion" do
      sign_in(listener)

      post "/live/rooms/#{room.id}/accept_speak_invitation.json",
           params: {
             participant_session_id: @listener_session_id,
           }

      expect(response.status).to eq(403)
      expect(room.room_memberships.find_by(user: listener)).to be_nil
    end

    context "when an invited listener's presence has lapsed" do
      before do
        Live::ParticipantTracker.set_speak_invitation(room.id, listener.id, inviter: room_owner)
        Live::ParticipantTracker.expire_presence(room.id, listener.id)
        sign_in(listener)
      end

      it "rejects the invitation" do
        post "/live/rooms/#{room.id}/accept_speak_invitation.json",
             params: {
               participant_session_id: @listener_session_id,
             }

        expect(response.status).to eq(403)
        expect(Live::ParticipantTracker.session_speaker?(room.id, listener.id)).to eq(false)
      end
    end
  end

  describe "#step_down" do
    include_context "with a listener in a stage room"

    it "lets a stage speaker step down to listener" do
      Live::StageRoles.grant_session_speaker!(room, listener)
      sign_in(listener)

      post "/live/rooms/#{room.id}/step_down.json",
           params: {
             participant_session_id: @listener_session_id,
           }

      expect(response.status).to eq(204)
      expect(room.room_memberships.find_by(user: listener)).to be_nil
      expect(Live::ParticipantTracker.get_metadata(room.id, listener.id)[:role]).to eq(
        "participant",
      )
    end

    it "returns 403 for a listener or room moderator" do
      sign_in(listener)
      post "/live/rooms/#{room.id}/step_down.json",
           params: {
             participant_session_id: @listener_session_id,
           }
      expect(response.status).to eq(403)

      Live::ParticipantTracker.add(room.id, room_owner.id)
      owner_session = Live::ParticipantTracker.create_participant_session!(room.id, room_owner.id)
      sign_in(room_owner)
      post "/live/rooms/#{room.id}/step_down.json",
           params: {
             participant_session_id: owner_session,
           }
      expect(response.status).to eq(403)
    end
  end

  describe "#mute_participant" do
    include_context "with a listener in a stage room"

    it "lets a room manager remotely mute a present speaker" do
      Live::StageRoles.assign_role!(room, listener, role: Live::RoomMembership::ROLE_SPEAKER)
      Live::ParticipantTracker.update_metadata(
        room.id,
        listener.id,
        role: "speaker",
        is_muted: false,
      )
      sign_in(room_owner)

      messages =
        MessageBus.track_publish(Live.room_channel(room.id)) do
          post "/live/rooms/#{room.id}/mute_participant.json", params: { user_id: listener.id }
        end

      expect(response.status).to eq(204)
      expect(Live::ParticipantTracker.get_metadata(room.id, listener.id)[:is_muted]).to eq(true)
      expect(
        messages.any? { |m| m.data[:type] == "force_mute" && m.data[:user_id] == listener.id },
      ).to eq(true)
    end

    it "forbids non-managers from muting other participants" do
      sign_in(other_listener)

      post "/live/rooms/#{room.id}/mute_participant.json", params: { user_id: listener.id }

      expect(response.status).to eq(403)
    end
  end
end
