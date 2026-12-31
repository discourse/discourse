# frozen_string_literal: true

require "rails_helper"

RSpec.describe Live::Livekit::IngressClient do
  fab!(:user)
  fab!(:room) { Fabricate(:live_room, public: true) }

  before do
    SiteSetting.live_enabled = true
    SiteSetting.live_livekit_url = "wss://livekit.example.com"
    SiteSetting.live_livekit_api_key = "lk_api_key"
    SiteSetting.live_livekit_api_secret = "lk_api_secret"
  end

  def twirp_stub(method)
    stub_request(:post, "https://livekit.example.com/twirp/livekit.Ingress/#{method}")
  end

  describe ".create" do
    it "creates a whip_passthrough ingress with ingressAdmin grant and obs:<user_id> identity" do
      captured_body = nil
      captured_claims = nil
      stub =
        twirp_stub("CreateIngress")
          .with do |request|
            captured_body = JSON.parse(request.body)
            token = request.headers["Authorization"].delete_prefix("Bearer ")
            captured_claims =
              JWT.decode(token, SiteSetting.live_livekit_api_secret, true, algorithm: "HS256").first
            true
          end
          .to_return(
            body: {
              ingressId: "IN_1",
              url: "https://whip.example.com/w",
              streamKey: "secret-key-123",
            }.to_json,
          )

      result = described_class.create(room, user: user, mode: "whip_passthrough")

      expect(stub).to have_been_requested.once
      expect(result[:ok]).to eq(true)
      expect(result[:data]["ingressId"]).to eq("IN_1")
      expect(captured_claims["video"]).to eq("ingressAdmin" => true)
      expect(captured_body["inputType"]).to eq("WHIP_INPUT")
      expect(captured_body["enableTranscoding"]).to eq(false)
      expect(captured_body["roomName"]).to eq(Live::Livekit.room_name(room))
      expect(captured_body["participantIdentity"]).to eq(Live::Livekit.obs_identity(user.id))
      expect(captured_body["participantName"]).to eq(user.username)
      expect(captured_body["video"]).to eq("name" => "obs-screen", "source" => "SCREEN_SHARE")
      expect(captured_body["audio"]).to eq(
        "name" => "obs-screen-audio",
        "source" => "SCREEN_SHARE_AUDIO",
      )
    end

    it "creates a whip_transcoded ingress with H264 and stereo Opus presets" do
      captured_body = nil
      twirp_stub("CreateIngress")
        .with do |request|
          captured_body = JSON.parse(request.body)
          true
        end
        .to_return(body: { ingressId: "IN_2" }.to_json)

      result = described_class.create(room, user: user, mode: "whip_transcoded")

      expect(result[:ok]).to eq(true)
      expect(captured_body["inputType"]).to eq("WHIP_INPUT")
      expect(captured_body["enableTranscoding"]).to eq(true)
      expect(captured_body["video"]["preset"]).to eq(described_class::TRANSCODED_VIDEO_PRESET)
      expect(captured_body["audio"]["preset"]).to eq(described_class::TRANSCODED_AUDIO_PRESET)
    end

    it "creates an rtmp ingress with presets and omits enableTranscoding" do
      captured_body = nil
      twirp_stub("CreateIngress")
        .with do |request|
          captured_body = JSON.parse(request.body)
          true
        end
        .to_return(body: { ingressId: "IN_3" }.to_json)

      result = described_class.create(room, user: user, mode: "rtmp")

      expect(result[:ok]).to eq(true)
      expect(captured_body["inputType"]).to eq("RTMP_INPUT")
      expect(captured_body).not_to have_key("enableTranscoding")
      expect(captured_body["video"]["preset"]).to eq(described_class::TRANSCODED_VIDEO_PRESET)
      expect(captured_body["audio"]["preset"]).to eq(described_class::TRANSCODED_AUDIO_PRESET)
    end

    it "recovers a matching ingress after an uncertain timeout" do
      created_name = nil
      twirp_stub("CreateIngress")
        .with do |request|
          created_name = JSON.parse(request.body)["name"]
          true
        end
        .to_raise(Net::ReadTimeout)
      twirp_stub("ListIngress").to_return do
        {
          body: {
            items: [
              { ingressId: "IN_other", name: "other" },
              { ingressId: "IN_ok", name: created_name },
            ],
          }.to_json,
        }
      end

      result = described_class.create(room, user: user, mode: "whip_passthrough")

      expect(result[:ok]).to eq(true)
      expect(result.dig(:data, "ingressId")).to eq("IN_ok")
    end

    it "redacts stream keys from error messages and verbose logs" do
      SiteSetting.live_verbose_logging = true
      secret = "sk_super_secret_obs_key"

      twirp_stub("CreateIngress").to_return(status: 400, body: "bad streamKey=#{secret}")
      logs =
        track_log_messages do
          result = described_class.create(room, user: user, mode: "whip_passthrough")
          expect(result[:ok]).to eq(false)
          expect(result[:error]).to eq("HTTP 400")
          expect(result[:error]).not_to include(secret)
        end
      expect(logs.warnings.join).not_to include(secret)

      twirp_stub("CreateIngress").to_return(status: 200, body: "{malformed #{secret}")
      twirp_stub("ListIngress").to_return(body: { items: [] }.to_json)
      logs =
        track_log_messages do
          result = described_class.create(room, user: user, mode: "whip_passthrough")
          expect(result[:ok]).to eq(false)
          expect(result[:uncertain]).to eq(true)
          expect(result[:error]).not_to include(secret)
        end
      expect(logs.warnings.join).not_to include(secret)
    end

    it "makes zero HTTP calls when livekit is unconfigured" do
      SiteSetting.live_livekit_api_secret = ""
      stub = twirp_stub("CreateIngress")

      result = described_class.create(room, user: user, mode: "whip_passthrough")

      expect(result[:ok]).to eq(false)
      expect(stub).not_to have_been_requested
    end
  end

  describe ".delete" do
    it "treats HTTP 200 and Twirp not_found 404 as ok" do
      twirp_stub("DeleteIngress").to_return(status: 200, body: "{}")
      expect(described_class.delete("IN_1")[:ok]).to eq(true)

      twirp_stub("DeleteIngress").to_return(
        status: 404,
        body: { code: "not_found", msg: "ingress not found" }.to_json,
      )
      expect(described_class.delete("IN_missing")[:ok]).to eq(true)
    end

    it "treats non-not_found HTTP 404 responses as failures" do
      twirp_stub("DeleteIngress").to_return(
        status: 404,
        body: { code: "bad_route", msg: "no handler" }.to_json,
      )
      result = described_class.delete("IN_bad_route")
      expect(result[:ok]).to eq(false)
      expect(result[:error]).to eq("HTTP 404")

      twirp_stub("DeleteIngress").to_return(status: 404, body: "not found")
      result = described_class.delete("IN_proxy_404")
      expect(result[:ok]).to eq(false)
      expect(result[:error]).to eq("HTTP 404")
    end
  end

  describe ".list" do
    it "filters by room_name and ingress_id when provided" do
      stub =
        twirp_stub("ListIngress").with(
          body: { roomName: "r1", ingressId: "IN_1" }.to_json,
        ).to_return(body: { items: [{ ingressId: "IN_1" }] }.to_json)

      result = described_class.list(room_name: "r1", ingress_id: "IN_1")

      expect(stub).to have_been_requested.once
      expect(result[:ok]).to eq(true)
      expect(result[:data]["items"].first["ingressId"]).to eq("IN_1")
    end
  end
end
