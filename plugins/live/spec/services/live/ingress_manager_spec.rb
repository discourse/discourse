# frozen_string_literal: true

require "rails_helper"

RSpec.describe Live::IngressManager do
  fab!(:user)
  fab!(:other_user, :user)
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
    Live::ParticipantTracker.add(room.id, user.id)
  end

  after do
    Live::ParticipantTracker.clear(room.id)
    Live::ParticipantTracker.clear_ingresses(room.id)
  end

  def stub_create(ingress_id: "IN_1", url: "https://whip.example.com", stream_key: "sk_secret_1")
    stub_request(
      :post,
      "https://livekit.example.com/twirp/livekit.Ingress/CreateIngress",
    ).to_return(
      body: {
        ingressId: ingress_id,
        url: url,
        streamKey: stream_key,
        inputType: "WHIP_INPUT",
      }.to_json,
    )
  end

  def stub_delete(status: 200)
    stub_request(
      :post,
      "https://livekit.example.com/twirp/livekit.Ingress/DeleteIngress",
    ).to_return(status: status, body: "{}")
  end

  def stub_expel
    stub_request(
      :post,
      "https://livekit.example.com/twirp/livekit.RoomService/RemoveParticipant",
    ).to_return(status: 200, body: "{}")
  end

  def stub_list(items:)
    stub_request(:post, "https://livekit.example.com/twirp/livekit.Ingress/ListIngress").to_return(
      body: { items: items }.to_json,
    )
  end

  describe ".start!" do
    it "returns credentials once and never persists stream_key or url in Redis" do
      stub_create(stream_key: "sk_never_in_redis")

      result = described_class.start!(room, user)

      expect(result).to eq(
        ingress_id: "IN_1",
        protocol: "whip",
        url: "https://whip.example.com",
        stream_key: "sk_never_in_redis",
        transcoding: false,
      )
      stored = Live::ParticipantTracker.get_ingress(room.id, user.id)
      expect(stored[:ingress_id]).to eq("IN_1")
      expect(stored[:active]).to eq(false)
      expect(stored).not_to have_key(:stream_key)
      expect(stored).not_to have_key(:url)
      raw =
        Discourse.redis.hget(
          "#{Live::ParticipantTracker::KEY_NAMESPACE}:#{room.id}:ingresses",
          user.id,
        )
      expect(raw).not_to include("sk_never_in_redis")
      expect(raw).not_to include("https://whip.example.com")
    end

    it "deletes an existing ingress for the user before creating a replacement" do
      stub_create(ingress_id: "IN_old")
      described_class.start!(room, user)

      delete_stub = stub_delete
      expel_stub = stub_expel
      stub_create(ingress_id: "IN_new")

      result = described_class.start!(room, user)

      expect(delete_stub).to have_been_requested.once
      expect(expel_stub).to have_been_requested.once
      expect(result[:ingress_id]).to eq("IN_new")
      expect(Live::ParticipantTracker.get_ingress(room.id, user.id)[:ingress_id]).to eq("IN_new")
    end

    it "enforces live_video_max_publishers across active metadata and tracked ingresses" do
      SiteSetting.live_video_max_publishers = 2
      Live::ParticipantTracker.add(room.id, other_user.id)
      Live::ParticipantTracker.set_ingress(
        room.id,
        other_user.id,
        ingress_id: "IN_other",
        user_id: other_user.id,
        input_type: "WHIP_INPUT",
        mode: "whip_passthrough",
        created_at: Time.now.to_f,
        active: false,
      )
      third = Fabricate(:user)
      Live::ParticipantTracker.add(room.id, third.id)
      Live::ParticipantTracker.update_metadata(room.id, third.id, { is_video_on: true })

      expect { described_class.start!(room, user) }.to raise_error(
        described_class::Error,
        I18n.t("live.errors.video_publisher_limit"),
      )
    end

    it "rejects mesh-pinned rooms" do
      Live::ParticipantTracker.clear_transport_pin(room.id)
      Live::ParticipantTracker.pin_transport!(room.id, "mesh")

      expect { described_class.start!(room, user) }.to raise_error(
        described_class::Error,
        I18n.t("live.errors.ingress_unavailable"),
      )
    end

    it "raises ForbiddenError when the user lacks ingress permission" do
      SiteSetting.live_livekit_ingress_allowed_groups = Group::AUTO_GROUPS[:admins].to_s

      expect { described_class.start!(room, user) }.to raise_error(described_class::ForbiddenError)
    end

    it "serializes creation per room and user with a distributed mutex" do
      lock_held_during_create = false
      mutex_key = "live:ingress:#{room.id}:#{user.id}"
      stub_request(
        :post,
        "https://livekit.example.com/twirp/livekit.Ingress/CreateIngress",
      ).to_return do
        lock_held_during_create = Discourse.redis.exists?(mutex_key)
        {
          body: {
            ingressId: "IN_locked",
            url: "https://whip.example.com",
            streamKey: "sk_locked",
            inputType: "WHIP_INPUT",
          }.to_json,
        }
      end

      described_class.start!(room, user)

      expect(lock_held_during_create).to eq(true)
      expect(Discourse.redis.exists?(mutex_key)).to eq(false)
    end

    it "revokes and discards a newly created ingress if the user left while creating" do
      delete_stub = stub_delete
      expel_stub = stub_expel
      stub_request(
        :post,
        "https://livekit.example.com/twirp/livekit.Ingress/CreateIngress",
      ).to_return do
        Live::ParticipantTracker.remove(room.id, user.id)
        {
          body: {
            ingressId: "IN_raced",
            url: "https://whip.example.com",
            streamKey: "sk_raced",
            inputType: "WHIP_INPUT",
          }.to_json,
        }
      end

      expect { described_class.start!(room, user) }.to raise_error(described_class::ForbiddenError)
      expect(delete_stub).to have_been_requested.once
      expect(expel_stub).to have_been_requested.once
      expect(Live::ParticipantTracker.get_ingress(room.id, user.id)).to be_nil
    end
  end

  describe ".stop_for_user!" do
    it "is a no-op with zero HTTP requests when no ingress is tracked" do
      delete_stub = stub_delete

      expect(described_class.stop_for_user!(room, user.id)).to eq(false)
      expect(delete_stub).not_to have_been_requested
    end

    it "deletes the ingress, expels obs:<user_id>, removes Redis state, and clears screen state" do
      stub_create
      described_class.start!(room, user)
      # active stays false without webhooks; screen state must still clear.
      Live::ParticipantTracker.update_metadata(room.id, user.id, { is_screen_sharing: true })
      delete_stub = stub_delete
      expel_stub = stub_expel

      described_class.stop_for_user!(room, user.id)

      expect(delete_stub).to have_been_requested.once
      expect(expel_stub).to have_been_requested.once
      expect(Live::ParticipantTracker.get_ingress(room.id, user.id)).to be_nil
      expect(Live::ParticipantTracker.get_metadata(room.id, user.id)[:is_screen_sharing]).to eq(
        false,
      )
    end

    it "does not remove, expel, or clear screen state for a newer ingress when a stale stop races replacement" do
      stub_create(ingress_id: "IN_old")
      described_class.start!(room, user)
      expel_stub = stub_expel

      stub_request(:post, "https://livekit.example.com/twirp/livekit.Ingress/DeleteIngress")
        .with(body: { ingressId: "IN_old" }.to_json)
        .to_return do
          Live::ParticipantTracker.set_ingress(
            room.id,
            user.id,
            ingress_id: "IN_new",
            user_id: user.id,
            input_type: "WHIP_INPUT",
            mode: "whip_passthrough",
            created_at: Time.now.to_f,
            active: true,
          )
          Live::ParticipantTracker.update_metadata(room.id, user.id, { is_screen_sharing: true })
          { status: 200, body: "{}" }
        end

      expect(described_class.stop_for_user!(room, user.id)).to eq(false)
      expect(expel_stub).not_to have_been_requested
      expect(Live::ParticipantTracker.get_ingress(room.id, user.id)[:ingress_id]).to eq("IN_new")
      expect(Live::ParticipantTracker.get_metadata(room.id, user.id)[:is_screen_sharing]).to eq(
        true,
      )
    end
  end

  describe ".handle_ingress_started and .handle_ingress_ended" do
    it "syncs active and screen sharing metadata for an authorized tracked ingress" do
      stub_create
      described_class.start!(room, user)
      Live::ParticipantTracker.update_metadata(room.id, user.id, { is_video_on: true })

      info = { "ingressId" => "IN_1", "participantIdentity" => Live::Livekit.obs_identity(user.id) }
      expect(described_class.handle_ingress_started(room, info)).to eq(true)
      expect(Live::ParticipantTracker.get_ingress(room.id, user.id)[:active]).to eq(true)
      expect(Live::ParticipantTracker.get_metadata(room.id, user.id)[:is_screen_sharing]).to eq(
        true,
      )
      expect(Live::ParticipantTracker.get_metadata(room.id, user.id)[:is_video_on]).to eq(false)

      expect(described_class.handle_ingress_ended(room, info)).to eq(true)
      expect(Live::ParticipantTracker.get_ingress(room.id, user.id)[:active]).to eq(false)
      expect(Live::ParticipantTracker.get_metadata(room.id, user.id)[:is_screen_sharing]).to eq(
        false,
      )
    end

    it "deletes and expels an untracked or unauthorized ingress on start" do
      delete_stub = stub_delete
      expel_stub = stub_expel

      info = {
        "ingressId" => "IN_rogue",
        "participantIdentity" => Live::Livekit.obs_identity(user.id),
      }
      expect(described_class.handle_ingress_started(room, info)).to eq(false)
      expect(delete_stub).to have_been_requested.once
      expect(expel_stub).to have_been_requested.once
    end
  end

  describe ".reconcile_pending!" do
    it "cleans up an ingress whose owner left the room" do
      stub_create
      described_class.start!(room, user)
      Live::ParticipantTracker.remove(room.id, user.id)
      list_stub =
        stub_list(
          items: [{ "ingressId" => "IN_1", "state" => { "status" => "ENDPOINT_PUBLISHING" } }],
        )
      delete_stub = stub_delete
      stub_expel

      described_class.reconcile_pending!

      expect(list_stub).to have_been_requested.once
      expect(delete_stub).to have_been_requested.once
      expect(Live::ParticipantTracker.get_ingress(room.id, user.id)).to be_nil
    end

    it "cleans up an inactive ingress past IDLE_TTL and keeps a fresh one" do
      stub_create
      described_class.start!(room, user)
      stub_list(items: [{ "ingressId" => "IN_1", "state" => { "status" => "ENDPOINT_INACTIVE" } }])
      delete_stub = stub_delete
      stub_expel

      described_class.reconcile_pending!
      expect(delete_stub).not_to have_been_requested
      expect(Live::ParticipantTracker.get_ingress(room.id, user.id)).to be_present

      info = Live::ParticipantTracker.get_ingress(room.id, user.id)
      Live::ParticipantTracker.set_ingress(
        room.id,
        user.id,
        info.merge(created_at: (described_class::IDLE_TTL + 1.minute).ago.to_f),
      )

      described_class.reconcile_pending!
      expect(delete_stub).to have_been_requested.once
      expect(Live::ParticipantTracker.get_ingress(room.id, user.id)).to be_nil
    end

    it "cleans up an ingress reported as ENDPOINT_COMPLETE" do
      stub_create
      described_class.start!(room, user)
      stub_list(items: [{ "ingressId" => "IN_1", "state" => { "status" => "ENDPOINT_COMPLETE" } }])
      delete_stub = stub_delete
      stub_expel

      described_class.reconcile_pending!

      expect(delete_stub).to have_been_requested.once
      expect(Live::ParticipantTracker.get_ingress(room.id, user.id)).to be_nil
    end

    it "retains failed DeleteIngress calls as pending revocations and retries on reconcile" do
      stub_create(ingress_id: "IN_fail_once")
      described_class.start!(room, user)
      stub_expel
      delete_stub =
        stub_request(:post, "https://livekit.example.com/twirp/livekit.Ingress/DeleteIngress")
          .to_return(status: 500, body: "boom")
          .then
          .to_return(status: 200, body: "{}")

      described_class.stop_for_room!(room)

      expect(delete_stub).to have_been_requested.once
      expect(Live::ParticipantTracker.get_ingress(room.id, user.id)).to be_nil
      expect(
        Live::ParticipantTracker
          .pending_ingress_revocations(room.id)
          .map { |entry| entry[:ingress_id] },
      ).to eq(["IN_fail_once"])
      expect(Live::ParticipantTracker.active_ingress_room_ids).to include(room.id)

      stub_list(
        items: [{ "ingressId" => "IN_fail_once", "state" => { "status" => "ENDPOINT_INACTIVE" } }],
      )
      described_class.reconcile_pending!

      expect(delete_stub).to have_been_requested.twice
      expect(Live::ParticipantTracker.pending_ingress_revocations(room.id)).to be_empty
      expect(Live::ParticipantTracker.active_ingress_room_ids).to be_empty
    end

    it "drops a pending revocation once ListIngress confirms the ingress is absent" do
      Live::ParticipantTracker.add_pending_ingress_revocation(room.id, "IN_gone", user_id: user.id)
      stub_list(items: [])
      delete_stub = stub_delete

      described_class.reconcile_pending!

      expect(delete_stub).not_to have_been_requested
      expect(Live::ParticipantTracker.pending_ingress_revocations(room.id)).to be_empty
      expect(Live::ParticipantTracker.active_ingress_room_ids).to be_empty
    end

    it "retries pending revocations when ingress is disabled globally" do
      stub_create(ingress_id: "IN_disabled")
      described_class.start!(room, user)
      stub_expel
      delete_stub =
        stub_request(:post, "https://livekit.example.com/twirp/livekit.Ingress/DeleteIngress")
          .to_return(status: 500, body: "boom")
          .then
          .to_return(status: 200, body: "{}")

      SiteSetting.live_livekit_ingress_enabled = false
      expect(
        Live::ParticipantTracker
          .pending_ingress_revocations(room.id)
          .map { |entry| entry[:ingress_id] },
      ).to eq(["IN_disabled"])

      described_class.reconcile_pending!
      expect(delete_stub).to have_been_requested.twice
      expect(Live::ParticipantTracker.pending_ingress_revocations(room.id)).to be_empty
      expect(Live::ParticipantTracker.active_ingress_room_ids).to be_empty
    end

    it "does not overwrite active state when the stored ingress id was replaced" do
      Live::ParticipantTracker.set_ingress(
        room.id,
        user.id,
        ingress_id: "IN_new",
        user_id: user.id,
        input_type: "WHIP_INPUT",
        mode: "whip_passthrough",
        created_at: Time.now.to_f,
        active: true,
      )

      updated =
        Live::ParticipantTracker.update_ingress_active(
          room.id,
          user.id,
          ingress_id: "IN_stale",
          active: false,
        )

      expect(updated).to eq(false)
      expect(Live::ParticipantTracker.get_ingress(room.id, user.id)[:active]).to eq(true)
    end

    it "keeps tracked ingress records without a TTL across set_ingress and heartbeat refresh" do
      stub_create(ingress_id: "IN_no_ttl")
      described_class.start!(room, user)
      Live::ParticipantTracker.refresh_transport_pin(room.id)

      key = "#{Live::ParticipantTracker::KEY_NAMESPACE}:#{room.id}:ingresses"
      expect(Discourse.redis.ttl(key)).to eq(-1)
    end
  end
end
