# frozen_string_literal: true

module Live
  module Livekit
    # Twirp-JSON client for LiveKit's Ingress service, which lets external
    # encoders (such as OBS Studio) publish screen video and audio via WHIP
    # or RTMP under a namespaced companion identity (`obs:<user_id>`).
    class IngressClient
      WHIP_INPUT = "WHIP_INPUT"
      RTMP_INPUT = "RTMP_INPUT"
      TRANSCODED_VIDEO_PRESET = "H264_1080P_30FPS_3_LAYERS_HIGH_MOTION"
      TRANSCODED_AUDIO_PRESET = "OPUS_STEREO_96KBPS"

      class << self
        def create(room, user:, mode:)
          mode = mode.to_s
          input_type = mode == "rtmp" ? RTMP_INPUT : WHIP_INPUT
          transcoding = mode != "whip_passthrough"
          name = "discourse-r#{room.id}-u#{user.id}-#{SecureRandom.hex(4)}"

          video = { name: "obs-screen", source: "SCREEN_SHARE" }
          audio = { name: "obs-screen-audio", source: "SCREEN_SHARE_AUDIO" }
          if transcoding
            video[:preset] = TRANSCODED_VIDEO_PRESET
            audio[:preset] = TRANSCODED_AUDIO_PRESET
          end

          body = {
            inputType: input_type,
            name: name,
            roomName: Livekit.room_name(room),
            participantIdentity: Livekit.obs_identity(user.id),
            participantName: user.username,
            video: video,
            audio: audio,
          }
          body[:enableTranscoding] = transcoding if input_type == WHIP_INPUT

          result = request("CreateIngress", body)
          return result unless result[:uncertain]

          listed = list(room_name: Livekit.room_name(room))
          return result unless listed[:ok]

          match = Array(listed[:data]["items"]).find { |item| item["name"] == name }
          match ? { ok: true, data: match, latency_ms: result[:latency_ms] } : result
        end

        def delete(ingress_id)
          request("DeleteIngress", { ingressId: ingress_id }, accept_not_found: true)
        end

        def list(room_name: nil, ingress_id: nil)
          body = {}
          body[:roomName] = room_name if room_name.present?
          body[:ingressId] = ingress_id if ingress_id.present?
          request("ListIngress", body)
        end

        private

        def request(method, body, accept_not_found: false)
          return { ok: false, error: "LiveKit is not configured" } unless Livekit.configured?

          started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
          response =
            Twirp.post(
              service: "Ingress",
              method: method,
              body: body,
              grants: {
                ingressAdmin: true,
              },
              timeout: 10,
            )
          latency_ms = elapsed_ms(started)

          if response.status == 200
            { ok: true, data: JSON.parse(response.body), latency_ms: latency_ms }
          elsif response.status == 404 && accept_not_found && twirp_not_found?(response.body)
            { ok: true, data: {}, latency_ms: latency_ms }
          else
            Live.warn("[live-livekit] #{method} failed: HTTP #{response.status}")
            { ok: false, error: "HTTP #{response.status}", latency_ms: latency_ms }
          end
        rescue FinalDestination::SSRFDetector::DisallowedIpError
          {
            ok: false,
            error: "The LiveKit URL resolves to an address this server is not allowed to reach",
            latency_ms: elapsed_ms(started),
          }
        rescue JSON::ParserError
          Live.warn("[live-livekit] #{method} failed: JSON::ParserError")
          {
            ok: false,
            error: "Invalid JSON response",
            uncertain: true,
            latency_ms: elapsed_ms(started),
          }
        rescue FinalDestination::RequestError => e
          Live.warn("[live-livekit] #{method} failed: #{e.class}")
          { ok: false, error: e.class.to_s, uncertain: true, latency_ms: elapsed_ms(started) }
        end

        def twirp_not_found?(body)
          parsed = JSON.parse(body.to_s)
          parsed.is_a?(Hash) && parsed["code"] == "not_found"
        rescue JSON::ParserError
          false
        end

        def elapsed_ms(started)
          return 0 if started.nil?

          ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - started) * 1000).round
        end
      end
    end
  end
end
