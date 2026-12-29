# frozen_string_literal: true

require "rails_helper"

RSpec.describe Jobs::Live::ReconcileIngresses do
  fab!(:user)
  fab!(:room) { Fabricate(:live_room, public: true, video_enabled: true) }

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

  it "makes zero HTTP requests when no rooms have active ingresses" do
    stub = stub_request(:post, %r{\Ahttps://livekit\.example\.com/twirp/})

    described_class.new.execute({})

    expect(stub).not_to have_been_requested
  end

  it "reconciles tracked rooms and deletes orphaned ingresses" do
    Live::ParticipantTracker.set_ingress(
      room.id,
      user.id,
      ingress_id: "IN_orphan",
      user_id: user.id,
      input_type: "WHIP_INPUT",
      mode: "whip_passthrough",
      created_at: Time.now.to_f,
      active: false,
    )
    list_stub =
      stub_request(
        :post,
        "https://livekit.example.com/twirp/livekit.Ingress/ListIngress",
      ).to_return(
        body: {
          items: [{ ingressId: "IN_orphan", state: { status: "ENDPOINT_PUBLISHING" } }],
        }.to_json,
      )
    delete_stub =
      stub_request(
        :post,
        "https://livekit.example.com/twirp/livekit.Ingress/DeleteIngress",
      ).to_return(status: 200, body: "{}")
    stub_request(
      :post,
      "https://livekit.example.com/twirp/livekit.RoomService/RemoveParticipant",
    ).to_return(status: 200, body: "{}")

    described_class.new.execute({})

    expect(list_stub).to have_been_requested.once
    expect(delete_stub).to have_been_requested.once
    expect(Live::ParticipantTracker.get_ingress(room.id, user.id)).to be_nil
    expect(Live::ParticipantTracker.active_ingress_room_ids).to be_empty
  end

  it "retries pending revocations while live_enabled is false" do
    Live::ParticipantTracker.set_ingress(
      room.id,
      user.id,
      ingress_id: "IN_disable_fail",
      user_id: user.id,
      input_type: "WHIP_INPUT",
      mode: "whip_passthrough",
      created_at: Time.now.to_f,
      active: true,
    )
    delete_stub =
      stub_request(:post, "https://livekit.example.com/twirp/livekit.Ingress/DeleteIngress")
        .to_return(status: 500, body: "boom")
        .then
        .to_return(status: 200, body: "{}")
    stub_request(
      :post,
      "https://livekit.example.com/twirp/livekit.RoomService/RemoveParticipant",
    ).to_return(status: 200, body: "{}")

    SiteSetting.live_enabled = false

    expect(delete_stub).to have_been_requested.once
    expect(
      Live::ParticipantTracker
        .pending_ingress_revocations(room.id)
        .map { |entry| entry[:ingress_id] },
    ).to eq(["IN_disable_fail"])

    described_class.new.execute({})

    expect(delete_stub).to have_been_requested.twice
    expect(Live::ParticipantTracker.pending_ingress_revocations(room.id)).to be_empty
    expect(Live::ParticipantTracker.active_ingress_room_ids).to be_empty
  end

  it "drains tracked ingresses while live_enabled is false" do
    delete_stub =
      stub_request(
        :post,
        "https://livekit.example.com/twirp/livekit.Ingress/DeleteIngress",
      ).to_return(status: 200, body: "{}")
    expel_stub =
      stub_request(
        :post,
        "https://livekit.example.com/twirp/livekit.RoomService/RemoveParticipant",
      ).to_return(status: 200, body: "{}")

    SiteSetting.live_enabled = false
    Live::ParticipantTracker.set_ingress(
      room.id,
      user.id,
      ingress_id: "IN_tracked_disabled",
      user_id: user.id,
      input_type: "WHIP_INPUT",
      mode: "whip_passthrough",
      created_at: Time.now.to_f,
      active: true,
    )

    described_class.new.execute({})

    expect(delete_stub).to have_been_requested.once
    expect(expel_stub).to have_been_requested.once
    expect(Live::ParticipantTracker.get_ingress(room.id, user.id)).to be_nil
    expect(Live::ParticipantTracker.active_ingress_room_ids).to be_empty
  end
end
