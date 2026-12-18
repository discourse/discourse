# frozen_string_literal: true

module Live
  module Livekit
    # Twirp-JSON client for LiveKit's Egress service, which records rooms
    # server-side. Dedicated S3 settings override the egress deployment's
    # storage configuration and are required for recording on LiveKit Cloud.
    #
    # Unlike RoomServiceClient's fire-and-forget sync calls, these return a
    # structured result: the caller (RecordingManager) must know whether a
    # recording actually started before telling a room it is being recorded.
    class EgressClient
      class << self
        def start_room_composite(room, filepath:)
          output = { filepath: filepath }
          if SiteSetting.live_livekit_recording_s3_bucket.present?
            validator = LiveLivekitRecordingS3BucketValidator.new
            unless validator.valid_value?(SiteSetting.live_livekit_recording_s3_bucket)
              Live.warn(
                "[live-livekit] StartRoomCompositeEgress refused: invalid recording storage configuration",
              )
              return { ok: false, error: validator.error_message }
            end

            output[:s3] = {
              bucket: SiteSetting.live_livekit_recording_s3_bucket,
              region: SiteSetting.live_livekit_recording_s3_region,
              accessKey: SiteSetting.live_livekit_recording_s3_access_key_id,
              secret: SiteSetting.live_livekit_recording_s3_secret_access_key,
            }
            if SiteSetting.live_livekit_recording_s3_endpoint.present?
              output[:s3][:endpoint] = SiteSetting.live_livekit_recording_s3_endpoint
              output[:s3][:forcePathStyle] = true
            end
          end

          result =
            request(
              "StartRoomCompositeEgress",
              roomName: Livekit.room_name(room),
              audioOnly: !room.video_enabled?,
              fileOutputs: [output],
            )
          return result unless result[:uncertain]

          # A lost acknowledgement does not mean the recorder failed to start.
          # Only adopt the egress with this attempt's random storage path.
          active = request("ListEgress", roomName: Livekit.room_name(room), active: true)
          return result unless active[:ok]

          match =
            Array(active[:data]["items"]).find do |item|
              composite = item["roomComposite"] || item["room_composite"] || {}
              files = composite["fileOutputs"] || composite["file_outputs"]
              Array(files).any? { |file| file["filepath"] == filepath }
            end
          match ? { ok: true, data: match } : result
        end

        def stop(egress_id)
          request("StopEgress", egressId: egress_id)
        end

        def list(egress_id:)
          request("ListEgress", egressId: egress_id)
        end

        private

        def request(method, body)
          return { ok: false, error: "LiveKit is not configured" } unless Livekit.configured?

          response =
            Twirp.post(
              service: "Egress",
              method: method,
              body: body,
              grants: {
                roomRecord: true,
              },
              timeout: 10,
            )

          if response.status == 200
            { ok: true, data: JSON.parse(response.body) }
          else
            Live.warn(
              "[live-livekit] #{method} failed: " \
                "HTTP #{response.status}",
            )
            { ok: false, error: "HTTP #{response.status}" }
          end
        rescue FinalDestination::SSRFDetector::DisallowedIpError
          {
            ok: false,
            error: "The LiveKit URL resolves to an address this server is not allowed to reach",
          }
        rescue FinalDestination::RequestError, JSON::ParserError => e
          message = redact_credentials(e.message)
          Live.warn("[live-livekit] #{method} failed: #{e.class}")
          { ok: false, error: "#{e.class}: #{message}", uncertain: true }
        end

        def redact_credentials(message)
          message = message.to_s
          [
            SiteSetting.live_livekit_recording_s3_access_key_id,
            SiteSetting.live_livekit_recording_s3_secret_access_key,
          ].each do |credential|
            message = message.gsub(credential, "[FILTERED]") if credential.present?
          end
          message
        end
      end
    end
  end
end
