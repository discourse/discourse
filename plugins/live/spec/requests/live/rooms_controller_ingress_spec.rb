# frozen_string_literal: true

require "rails_helper"

RSpec.describe Live::RoomsController do
  fab!(:admin)
  fab!(:creator, :user)
  fab!(:user)
  fab!(:other_user, :user)
  fab!(:room) { Fabricate(:live_room, public: true, creator: creator, video_enabled: true) }

  before do
    SiteSetting.live_enabled = true
    SiteSetting.live_allowed_groups = Group::AUTO_GROUPS[:logged_in_users].to_s
    SiteSetting.live_screen_share_allowed_groups = Group::AUTO_GROUPS[:logged_in_users].to_s
    SiteSetting.live_livekit_url = "wss://livekit.example.com"
    SiteSetting.live_livekit_api_key = "lk_api_key"
    SiteSetting.live_livekit_api_secret = "lk_api_secret"
    SiteSetting.live_livekit_room_policy = "all_rooms"
    SiteSetting.live_livekit_ingress_enabled = true
    SiteSetting.live_livekit_ingress_allowed_groups = Group::AUTO_GROUPS[:logged_in_users].to_s
    Live::ParticipantTracker.pin_transport!(room.id, "livekit")
  end

  after do
    Live::ParticipantTracker.clear(room.id)
    Live::ParticipantTracker.clear_ingresses(room.id)
  end

  def join_user(target_user)
    Live::ParticipantTracker.add(room.id, target_user.id)
    Live::ParticipantTracker.create_participant_session!(room.id, target_user.id)
  end

  def stub_create(ingress_id: "IN_1", stream_key: "sk_secret_obs")
    stub_request(
      :post,
      "https://livekit.example.com/twirp/livekit.Ingress/CreateIngress",
    ).to_return(
      body: {
        ingressId: ingress_id,
        url: "https://whip.example.com/w",
        streamKey: stream_key,
        inputType: "WHIP_INPUT",
      }.to_json,
    )
  end

  def stub_delete
    stub_request(
      :post,
      "https://livekit.example.com/twirp/livekit.Ingress/DeleteIngress",
    ).to_return(status: 200, body: "{}")
  end

  def stub_expel
    stub_request(
      :post,
      "https://livekit.example.com/twirp/livekit.RoomService/RemoveParticipant",
    ).to_return(status: 200, body: "{}")
  end

  def stub_room_service
    stub_request(
      :post,
      "https://livekit.example.com/twirp/livekit.RoomService/DeleteRoom",
    ).to_return(status: 200, body: "{}")
    stub_request(
      :post,
      "https://livekit.example.com/twirp/livekit.RoomService/UpdateParticipant",
    ).to_return(status: 200, body: "{}")
    stub_expel
  end

  describe "#create_ingress" do
    it "requires a valid participant session" do
      sign_in(user)
      post "/live/rooms/#{room.id}/ingress.json"
      expect(response.status).to eq(403)
    end

    it "creates an ingress with Cache-Control: no-store and does not leak stream_key elsewhere" do
      session_id = join_user(user)
      sign_in(user)
      stub_create(stream_key: "sk_top_secret")

      messages =
        MessageBus.track_publish(Live.room_channel(room.id)) do
          post "/live/rooms/#{room.id}/ingress.json", params: { participant_session_id: session_id }
        end

      expect(response.status).to eq(200)
      expect(response.headers["Cache-Control"]).to include("no-store")
      expect(response.parsed_body["ingress"]).to eq(
        "ingress_id" => "IN_1",
        "protocol" => "whip",
        "url" => "https://whip.example.com/w",
        "stream_key" => "sk_top_secret",
        "transcoding" => false,
      )
      expect(messages.to_json).not_to include("sk_top_secret")

      get "/live/rooms/#{room.id}.json"
      expect(response.body).not_to include("sk_top_secret")
    end

    it "returns 403 when user lacks ingress group permission" do
      SiteSetting.live_livekit_ingress_allowed_groups = Group::AUTO_GROUPS[:admins].to_s
      session_id = join_user(user)
      sign_in(user)
      stub = stub_create

      post "/live/rooms/#{room.id}/ingress.json", params: { participant_session_id: session_id }

      expect(response.status).to eq(403)
      expect(stub).not_to have_been_requested
    end

    it "returns 422 on mesh-pinned rooms" do
      Live::ParticipantTracker.clear_transport_pin(room.id)
      Live::ParticipantTracker.pin_transport!(room.id, "mesh")
      session_id = join_user(user)
      sign_in(user)

      post "/live/rooms/#{room.id}/ingress.json", params: { participant_session_id: session_id }

      expect(response.status).to eq(422)
    end

    it "rate limits repeated creation attempts" do
      RateLimiter.enable
      session_id = join_user(user)
      sign_in(user)
      stub_create
      stub_delete
      stub_expel

      10.times do
        post "/live/rooms/#{room.id}/ingress.json", params: { participant_session_id: session_id }
        expect(response.status).to eq(200)
      end

      post "/live/rooms/#{room.id}/ingress.json", params: { participant_session_id: session_id }
      expect(response.status).to eq(429)
    end
  end

  describe "#destroy_ingress" do
    it "stops the user's ingress and is idempotent" do
      session_id = join_user(user)
      sign_in(user)
      stub_create
      post "/live/rooms/#{room.id}/ingress.json", params: { participant_session_id: session_id }
      delete_stub = stub_delete
      stub_expel

      delete "/live/rooms/#{room.id}/ingress.json", params: { participant_session_id: session_id }
      expect(response.status).to eq(204)
      expect(delete_stub).to have_been_requested.once

      delete "/live/rooms/#{room.id}/ingress.json", params: { participant_session_id: session_id }
      expect(response.status).to eq(204)
      expect(delete_stub).to have_been_requested.once
    end

    it "returns 422 and keeps state when both DeleteIngress and RemoveParticipant fail" do
      session_id = join_user(user)
      sign_in(user)
      stub_create
      post "/live/rooms/#{room.id}/ingress.json", params: { participant_session_id: session_id }
      Live::ParticipantTracker.update_metadata(room.id, user.id, { is_screen_sharing: true })

      stub_request(
        :post,
        "https://livekit.example.com/twirp/livekit.Ingress/DeleteIngress",
      ).to_return(status: 500, body: "boom")
      stub_request(
        :post,
        "https://livekit.example.com/twirp/livekit.RoomService/RemoveParticipant",
      ).to_return(status: 500, body: "boom")

      delete "/live/rooms/#{room.id}/ingress.json", params: { participant_session_id: session_id }

      expect(response.status).to eq(422)
      expect(response.parsed_body["errors"]).to include(I18n.t("live.errors.ingress_stop_failed"))
      expect(Live::ParticipantTracker.get_ingress(room.id, user.id)).to be_present
      expect(
        Live::ParticipantTracker
          .pending_ingress_revocations(room.id)
          .map { |entry| entry[:ingress_id] },
      ).to include("IN_1")
      expect(Live::ParticipantTracker.get_metadata(room.id, user.id)[:is_screen_sharing]).to eq(
        true,
      )
    end

    it "returns 204 and retains pending revocation when DeleteIngress fails but RemoveParticipant succeeds" do
      session_id = join_user(user)
      sign_in(user)
      stub_create
      post "/live/rooms/#{room.id}/ingress.json", params: { participant_session_id: session_id }
      Live::ParticipantTracker.update_metadata(room.id, user.id, { is_screen_sharing: true })

      stub_request(
        :post,
        "https://livekit.example.com/twirp/livekit.Ingress/DeleteIngress",
      ).to_return(status: 500, body: "boom")
      expel_stub = stub_expel

      delete "/live/rooms/#{room.id}/ingress.json", params: { participant_session_id: session_id }

      expect(response.status).to eq(204)
      expect(expel_stub).to have_been_requested.once
      expect(Live::ParticipantTracker.get_ingress(room.id, user.id)).to be_nil
      expect(
        Live::ParticipantTracker
          .pending_ingress_revocations(room.id)
          .map { |entry| entry[:ingress_id] },
      ).to include("IN_1")
      expect(Live::ParticipantTracker.get_metadata(room.id, user.id)[:is_screen_sharing]).to eq(
        false,
      )
    end
  end

  describe "revocation hooks" do
    def start_ingress_for(target_user)
      session_id = join_user(target_user)
      stub_create
      Live::IngressManager.start!(room, target_user)
      session_id
    end

    it "deletes ingress on leave" do
      session_id = start_ingress_for(user)
      delete_stub = stub_delete
      stub_room_service
      sign_in(user)

      delete "/live/rooms/#{room.id}/leave.json", params: { participant_session_id: session_id }

      expect(response.status).to eq(204)
      expect(delete_stub).to have_been_requested.once
      expect(Live::ParticipantTracker.get_ingress(room.id, user.id)).to be_nil
    end

    it "deletes ingress on kick" do
      start_ingress_for(user)
      delete_stub = stub_delete
      stub_room_service
      sign_in(creator)

      delete "/live/rooms/#{room.id}/kick.json", params: { user_id: user.id }

      expect(response.status).to eq(204)
      expect(delete_stub).to have_been_requested.once
    end

    it "deletes ingress on step_down" do
      room.update!(room_type: Live::Room::ROOM_TYPE_STAGE)
      room.room_memberships.create!(user: user, role: Live::RoomMembership::ROLE_SPEAKER)
      session_id = start_ingress_for(user)
      delete_stub = stub_delete
      stub_room_service
      sign_in(user)

      post "/live/rooms/#{room.id}/step_down.json", params: { participant_session_id: session_id }

      expect(response.status).to eq(204)
      expect(delete_stub).to have_been_requested.once
    end

    it "deletes ingress when room membership is demoted in a stage room" do
      room.update!(room_type: Live::Room::ROOM_TYPE_STAGE)
      membership =
        room.room_memberships.create!(user: user, role: Live::RoomMembership::ROLE_SPEAKER)
      start_ingress_for(user)
      delete_stub = stub_delete
      stub_room_service
      sign_in(creator)

      put "/live/rooms/#{room.id}/memberships/#{membership.id}.json",
          params: {
            role: "participant",
          }

      expect(response.status).to eq(200)
      expect(delete_stub).to have_been_requested.once
    end

    it "deletes ingress when room video_enabled flips to false" do
      start_ingress_for(user)
      delete_stub = stub_delete
      stub_expel
      sign_in(creator)

      put "/live/rooms/#{room.id}.json", params: { room: { video_enabled: false } }

      expect(response.status).to eq(200)
      expect(delete_stub).to have_been_requested.once
    end

    it "deletes ingress when room is destroyed" do
      start_ingress_for(user)
      delete_stub = stub_delete
      stub_room_service
      sign_in(creator)

      delete "/live/rooms/#{room.id}.json"

      expect(response.status).to eq(200)
      expect(delete_stub).to have_been_requested.once
    end

    it "deletes ingress on AdminRoomsController#end_call" do
      start_ingress_for(user)
      delete_stub = stub_delete
      stub_room_service
      sign_in(admin)

      post "/admin/plugins/live/rooms/#{room.id}/end_call.json"

      expect(response.status).to eq(204)
      expect(delete_stub).to have_been_requested.once
    end

    it "deletes all ingresses when live_livekit_ingress_enabled is disabled" do
      start_ingress_for(user)
      delete_stub = stub_delete
      stub_expel

      SiteSetting.live_livekit_ingress_enabled = false

      expect(delete_stub).to have_been_requested.once
      expect(Live::ParticipantTracker.active_ingress_room_ids).to be_empty
    end
  end
end
