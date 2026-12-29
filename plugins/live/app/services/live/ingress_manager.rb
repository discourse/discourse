# frozen_string_literal: true

module Live
  # Coordinates ephemeral LiveKit Ingress sessions for OBS / external encoder
  # screen sharing: authorization, publisher-limit enforcement, Redis metadata
  # tracking (never storing stream keys), webhook state sync, and teardown.
  class IngressManager
    class Error < StandardError
    end

    class ForbiddenError < Error
    end

    IDLE_TTL = 15.minutes
    TERMINAL_INGRESS_STATUSES = ["ENDPOINT_COMPLETE", "ENDPOINT_ERROR", 3, 4].freeze
    INACTIVE_INGRESS_STATUSES = ["ENDPOINT_INACTIVE", 0, nil].freeze
    ACTIVE_INGRESS_STATUSES = ["ENDPOINT_BUFFERING", "ENDPOINT_PUBLISHING", 1, 2].freeze

    class << self
      def available_for?(room)
        SiteSetting.live_enabled && SiteSetting.live_livekit_ingress_enabled &&
          Live::Livekit.configured? &&
          Live::ParticipantTracker.pinned_transport(room.id) == "livekit"
      end

      def publisher_count(room, exclude_user_id: nil)
        active_ids = Live::ParticipantTracker.user_ids(room.id)
        all_metadata = Live::ParticipantTracker.get_all_metadata(room.id)
        ingress_user_ids = Live::ParticipantTracker.get_all_ingresses(room.id).keys

        publishing_ids =
          active_ids.select do |user_id|
            metadata = all_metadata[user_id] || {}
            metadata[:is_video_on] || metadata[:is_screen_sharing]
          end

        combined = publishing_ids | ingress_user_ids
        combined.delete(exclude_user_id.to_i) if exclude_user_id
        combined.size
      end

      def start!(room, user)
        DistributedMutex.synchronize("live:ingress:#{room.id}:#{user.id}", validity: 30) do
          raise Error, I18n.t("live.errors.ingress_unavailable") unless available_for?(room)
          unless user.guardian.can_use_live_ingress?(room)
            raise ForbiddenError, I18n.t("live.errors.ingress_not_allowed")
          end
          if publisher_count(room, exclude_user_id: user.id) >=
               SiteSetting.live_video_max_publishers
            raise Error, I18n.t("live.errors.video_publisher_limit")
          end

          if Live::ParticipantTracker.get_ingress(room.id, user.id)
            stop_for_user!(room, user.id, clear_screen_state: false)
          end

          mode = SiteSetting.live_livekit_ingress_mode.to_s
          result = Live::Livekit::IngressClient.create(room, user: user, mode: mode)
          raise Error, I18n.t("live.errors.ingress_failed") unless result[:ok]

          data = result[:data] || {}
          ingress_id = data["ingressId"] || data["ingress_id"]
          url = data["url"]
          stream_key = data["streamKey"] || data["stream_key"]
          input_type =
            data["inputType"] || data["input_type"] ||
              (mode == "rtmp" ? "RTMP_INPUT" : "WHIP_INPUT")

          if ingress_id.blank? || url.blank? || stream_key.blank?
            revoke_ingress_id!(room, ingress_id, user_id: user.id) if ingress_id.present?
            raise Error, I18n.t("live.errors.ingress_failed")
          end

          unless available_for?(room) && user.guardian.can_use_live_ingress?(room) &&
                   Live::ParticipantTracker.user_ids(room.id).include?(user.id)
            revoke_ingress_id!(room, ingress_id, user_id: user.id)
            if Live::Livekit.configured?
              Live::Livekit::RoomServiceClient.expel(
                Live::Livekit.room_name(room),
                Live::Livekit.obs_identity(user.id),
              )
            end
            raise ForbiddenError, I18n.t("live.errors.ingress_not_allowed")
          end

          Live::ParticipantTracker.set_ingress(
            room.id,
            user.id,
            ingress_id: ingress_id,
            user_id: user.id,
            input_type: input_type,
            mode: mode,
            created_at: Time.now.to_f,
            active: false,
          )

          {
            ingress_id: ingress_id,
            protocol: mode == "rtmp" ? "rtmp" : "whip",
            url: url,
            stream_key: stream_key,
            transcoding: mode != "whip_passthrough",
          }
        end
      end

      def stop_for_user!(room, user_id, clear_screen_state: true, raise_on_failure: false)
        user_id = user_id.to_i
        return false if user_id <= 0

        info = Live::ParticipantTracker.get_ingress(room.id, user_id)
        return false if info.nil?

        deleted =
          if info[:ingress_id].present?
            revoke_ingress_id!(room, info[:ingress_id], user_id: user_id)
          else
            true
          end
        expel_attempted = false
        if raise_on_failure && !deleted
          expel_attempted = true
          expelled =
            if Live::Livekit.configured?
              Live::Livekit::RoomServiceClient.expel(
                Live::Livekit.room_name(room),
                Live::Livekit.obs_identity(user_id),
              )[
                :ok
              ]
            else
              false
            end
          raise Error, I18n.t("live.errors.ingress_stop_failed") unless expelled
        end

        removed =
          Live::ParticipantTracker.remove_ingress(room.id, user_id, ingress_id: info[:ingress_id])
        return false unless removed

        if !expel_attempted && Live::Livekit.configured?
          Live::Livekit::RoomServiceClient.expel(
            Live::Livekit.room_name(room),
            Live::Livekit.obs_identity(user_id),
          )
        end

        clear_screen_sharing_metadata(room, user_id) if clear_screen_state && room.persisted?
        true
      end

      def stop_for_room!(room, clear_screen_state: room.persisted?)
        ingresses = Live::ParticipantTracker.get_all_ingresses(room.id)
        pending = Live::ParticipantTracker.pending_ingress_revocations(room.id)
        return if ingresses.empty? && pending.empty?

        ingresses.each_key do |user_id|
          stop_for_user!(room, user_id, clear_screen_state: clear_screen_state)
        end
        pending.each do |entry|
          revoke_ingress_id!(room, entry[:ingress_id], user_id: entry[:user_id])
          if entry[:user_id].to_i.positive? &&
               !Live::ParticipantTracker.get_ingress(room.id, entry[:user_id]) &&
               Live::Livekit.configured?
            Live::Livekit::RoomServiceClient.expel(
              Live::Livekit.room_name(room),
              Live::Livekit.obs_identity(entry[:user_id]),
            )
          end
        end
      end

      def stop_all!
        room_ids = Live::ParticipantTracker.active_ingress_room_ids
        return if room_ids.empty?

        rooms = Live::Room.where(id: room_ids).index_by(&:id)
        room_ids.each do |room_id|
          room = rooms[room_id] || Live::Room.new(id: room_id)
          stop_for_room!(room, clear_screen_state: rooms.key?(room_id))
        end
      end

      def handle_ingress_started(room, ingress_info)
        ingress_id = (ingress_info["ingressId"] || ingress_info["ingress_id"]).to_s
        identity =
          (ingress_info["participantIdentity"] || ingress_info["participant_identity"]).to_s
        user_id = Live::Livekit.obs_user_id(identity)
        tracked = user_id ? Live::ParticipantTracker.get_ingress(room.id, user_id) : nil

        valid =
          user_id.present? && tracked.present? && ingress_id.present? &&
            tracked[:ingress_id] == ingress_id && available_for?(room) &&
            Live::ParticipantTracker.user_ids(room.id).include?(user_id) &&
            User.find_by(id: user_id)&.guardian&.can_use_live_ingress?(room)

        unless valid
          revoke_ingress_id!(room, ingress_id, user_id: user_id || 0) if ingress_id.present?
          if identity.present? && Live::Livekit.configured?
            Live::Livekit::RoomServiceClient.expel(Live::Livekit.room_name(room), identity)
          end
          if tracked && ingress_id.present? && tracked[:ingress_id] == ingress_id
            Live::ParticipantTracker.remove_ingress(room.id, user_id, ingress_id: ingress_id)
          end
          return false
        end

        mark_ingress_active(room, user_id, tracked)
        true
      end

      def handle_ingress_ended(room, ingress_info)
        ingress_id = (ingress_info["ingressId"] || ingress_info["ingress_id"]).to_s
        identity =
          (ingress_info["participantIdentity"] || ingress_info["participant_identity"]).to_s
        user_id = Live::Livekit.obs_user_id(identity)
        return false if user_id.nil?

        tracked = Live::ParticipantTracker.get_ingress(room.id, user_id)
        return false if tracked.nil?
        return false if ingress_id.present? && tracked[:ingress_id] != ingress_id

        mark_ingress_inactive(room, user_id, tracked)
        true
      end

      def handle_obs_participant_join(room, user_id)
        tracked = Live::ParticipantTracker.get_ingress(room.id, user_id)
        return false if tracked.nil?

        mark_ingress_active(room, user_id, tracked)
        true
      end

      def handle_obs_participant_left(room, user_id)
        tracked = Live::ParticipantTracker.get_ingress(room.id, user_id)
        mark_ingress_inactive(room, user_id, tracked) if tracked
        clear_screen_sharing_metadata(room, user_id) if room.persisted?
        true
      end

      def reconcile_pending!
        room_ids = Live::ParticipantTracker.active_ingress_room_ids
        return if room_ids.empty?

        rooms = Live::Room.where(id: room_ids).index_by(&:id)
        room_ids.each { |room_id| reconcile_room(room_id, rooms[room_id]) }
      end

      private

      def reconcile_room(room_id, room)
        ingresses = Live::ParticipantTracker.get_all_ingresses(room_id)
        pending_revocations = Live::ParticipantTracker.pending_ingress_revocations(room_id)
        if ingresses.empty? && pending_revocations.empty?
          Live::ParticipantTracker.clear_ingresses(room_id)
          return
        end

        target_room = room || Live::Room.new(id: room_id)
        if room.nil? || !available_for?(room)
          stop_for_room!(target_room, clear_screen_state: room.present?)
          return
        end

        present_ids =
          (
            Live::ParticipantTracker.user_ids(room.id) |
              Live::ParticipantTracker.resuming_user_ids(room.id)
          ).to_set
        users = User.where(id: ingresses.keys).index_by(&:id)
        listed = Live::Livekit::IngressClient.list(room_name: Live::Livekit.room_name(room))
        remote_by_id =
          if listed[:ok]
            Array(listed[:data]["items"]).index_by do |item|
              (item["ingressId"] || item["ingress_id"]).to_s
            end
          end

        ingresses.each do |user_id, info|
          user = users[user_id]
          if present_ids.exclude?(user_id) || user.nil? ||
               !user.guardian.can_use_live_ingress?(room)
            stop_for_user!(room, user_id)
            next
          end

          age = Time.now.to_f - info[:created_at].to_f
          if listed[:ok]
            remote = remote_by_id[info[:ingress_id].to_s]
            status = remote&.dig("state", "status")
            if remote.nil? || TERMINAL_INGRESS_STATUSES.include?(status)
              stop_for_user!(room, user_id)
            elsif INACTIVE_INGRESS_STATUSES.include?(status)
              mark_ingress_inactive(room, user_id, info) if info[:active]
              stop_for_user!(room, user_id) if age > IDLE_TTL.to_i
            elsif ACTIVE_INGRESS_STATUSES.include?(status) && !info[:active]
              Live::ParticipantTracker.update_ingress_active(
                room.id,
                user_id,
                ingress_id: info[:ingress_id],
                active: true,
              )
            end
          elsif !info[:active] && age > IDLE_TTL.to_i
            stop_for_user!(room, user_id)
          end
        end

        pending_revocations.each do |entry|
          if listed[:ok] && !remote_by_id.key?(entry[:ingress_id].to_s)
            Live::ParticipantTracker.remove_pending_ingress_revocation(room_id, entry[:ingress_id])
            next
          end

          revoke_ingress_id!(target_room, entry[:ingress_id], user_id: entry[:user_id])
          if entry[:user_id].to_i.positive? &&
               !Live::ParticipantTracker.get_ingress(room_id, entry[:user_id]) &&
               Live::Livekit.configured?
            Live::Livekit::RoomServiceClient.expel(
              Live::Livekit.room_name(target_room),
              Live::Livekit.obs_identity(entry[:user_id]),
            )
          end
        end
      end

      def revoke_ingress_id!(room, ingress_id, user_id:)
        return true if ingress_id.blank?

        result = Live::Livekit::IngressClient.delete(ingress_id)
        if result[:ok]
          Live::ParticipantTracker.remove_pending_ingress_revocation(room.id, ingress_id)
          true
        else
          Live::ParticipantTracker.add_pending_ingress_revocation(
            room.id,
            ingress_id,
            user_id: user_id,
          )
          false
        end
      end

      def mark_ingress_active(room, user_id, tracked)
        updated =
          Live::ParticipantTracker.update_ingress_active(
            room.id,
            user_id,
            ingress_id: tracked[:ingress_id],
            active: true,
          )
        return unless updated

        metadata = Live::ParticipantTracker.get_metadata(room.id, user_id)
        metadata[:is_screen_sharing] = true
        metadata[:is_video_on] = false
        Live::ParticipantTracker.update_metadata(room.id, user_id, metadata)
        Live::RoomBroadcaster.publish_participants_if_changed(room)
      end

      def mark_ingress_inactive(room, user_id, tracked)
        updated =
          Live::ParticipantTracker.update_ingress_active(
            room.id,
            user_id,
            ingress_id: tracked[:ingress_id],
            active: false,
          )
        return unless updated

        clear_screen_sharing_metadata(room, user_id) if room.persisted?
      end

      def clear_screen_sharing_metadata(room, user_id)
        metadata = Live::ParticipantTracker.get_metadata(room.id, user_id)
        return unless metadata[:is_screen_sharing]

        metadata[:is_screen_sharing] = false
        Live::ParticipantTracker.update_metadata(room.id, user_id, metadata)
        Live::RoomBroadcaster.publish_participants_if_changed(room)
      end
    end
  end
end
