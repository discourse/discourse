# frozen_string_literal: true

module Live
  class RoomBroadcaster
    def self.publish_participants(room)
      new(room).publish_participants
    end

    def self.publish_participants_if_changed(room)
      new(room).publish_participants_if_changed
    end

    def self.publish_kick(room, user_id)
      new(room).publish_kick(user_id)
    end

    def self.publish_role_change(room, user_id, new_role)
      new(room).publish_role_change(user_id, new_role)
    end

    def self.publish_hand_raise(room, user_id, raised:, raised_at: nil, reason: nil)
      new(room).publish_hand_raise(user_id, raised: raised, raised_at: raised_at, reason: reason)
    end

    def self.publish_speak_invitation(
      room,
      user_id,
      invited:,
      inviter: nil,
      invited_at: nil,
      reason: nil
    )
      new(room).publish_speak_invitation(
        user_id,
        invited: invited,
        inviter: inviter,
        invited_at: invited_at,
        reason: reason,
      )
    end

    def self.publish_force_mute(room, user_id, muted_by: nil)
      new(room).publish_force_mute(user_id, muted_by: muted_by)
    end

    def self.publish_reaction(room, user, emoji)
      new(room).publish_reaction(user, emoji)
    end

    # Someone in the room started ringing `user` — lets open room pages show
    # a pending tile for them without refetching the room.
    def self.publish_ringing(room, user, notified_at:)
      new(room).publish_room(
        type: "ringing",
        user: BasicUserSerializer.new(user, scope: Guardian.new(nil), root: false).as_json,
        notified_at: notified_at,
      )
    end

    # Each entry carries the sender's own publish entitlements: mesh peers
    # exchange media directly, so a receiver decides whether to play a video
    # or screen-audio track from this, not from its own rights. Every roster
    # a client can seed from goes through here so none of them lacks them.
    # Members the server has lost contact with but who can still resume are
    # flagged, so a roster never hides someone whose mesh media keeps flowing.
    def self.participant_entries(room, users, guardian:, metadata:, reconnecting_ids: [])
      entitlements = Live::MediaEntitlements.for_users(room, users)
      file_sender_ids = Live::FileTransferEntitlements.for_users(users)
      reconnecting_ids = reconnecting_ids.to_set

      users.map do |user|
        reconnecting = reconnecting_ids.include?(user.id)
        user_metadata = metadata[user.id] || {}
        # Role changes skip members who aren't present, so their stored role
        # can be stale; clients gate stage media on it.
        if reconnecting
          user_metadata =
            Live::StageRoles.reconcile_resumed_metadata!(room, user, user_metadata.dup)
        end

        entry =
          BasicUserSerializer
            .new(user, scope: guardian, root: false)
            .as_json
            .merge(user_metadata)
            .merge(entitlements[user.id] || Live::MediaEntitlements::NONE)
            .merge(
              can_send_files: file_sender_ids.include?(user.id),
              # Receivers apply the sender's upload extension list, which is
              # wider for staff.
              can_send_staff_file_types: file_sender_ids.include?(user.id) && user.staff?,
            )
        entry[:reconnecting] = true if reconnecting
        entry
      end
    end

    # The roster a room publishes plus its resuming ids, so one Redis read
    # serves both payload fields.
    def self.roster(room, guardian:)
      roster = Live::ParticipantTracker.roster(room.id)
      entries =
        participant_entries(
          room,
          roster.users,
          guardian: guardian,
          metadata: Live::ParticipantTracker.get_all_metadata(room.id),
          reconnecting_ids: roster.reconnecting_ids,
        )

      [entries, roster.resuming_ids]
    end

    def initialize(room)
      @room = room
    end

    def publish_participants(fingerprint: nil)
      participants, resuming_ids = self.class.roster(room, guardian: Guardian.new(nil))
      payload = {
        type: "participants",
        room_id: room.id,
        participants: participants,
        resuming_ids: resuming_ids,
      }

      MessageBus.publish(Live.room_channel(room.id), payload, **room_message_bus_targets)

      # Keep the stored fingerprint in sync so the heartbeat backstop doesn't
      # redundantly re-broadcast the state we just sent.
      Live::ParticipantTracker.update_fingerprint(room.id, fingerprint)
    end

    # Backstop for ghosts left by abrupt disconnects (refresh, tab close,
    # crash) that never sent a clean leave. Called on every heartbeat: it
    # compares the live membership/state against the last broadcast and emits a
    # single participants broadcast when — and only when — something changed.
    def publish_participants_if_changed
      fingerprint = Live::ParticipantTracker.participants_fingerprint(room.id)
      previous = Live::ParticipantTracker.swap_fingerprint(room.id, fingerprint)
      return if previous == fingerprint

      publish_participants(fingerprint: fingerprint)
    end

    def publish_room(payload)
      MessageBus.publish(
        Live.room_channel(room.id),
        payload.merge(room_id: room.id),
        **room_message_bus_targets,
      )
    end

    def publish_kick(user_id)
      MessageBus.publish(
        Live.room_channel(room.id),
        { type: "kicked", room_id: room.id },
        user_ids: [user_id],
      )
    end

    def publish_role_change(user_id, new_role)
      participant_ids = Live::ParticipantTracker.user_ids(room.id)
      return if participant_ids.empty?

      MessageBus.publish(
        Live.room_channel(room.id),
        { type: "role_change", room_id: room.id, user_id: user_id, role: new_role },
        user_ids: participant_ids,
      )
    end

    # Lightweight event alongside the authoritative participants broadcast, so
    # clients can toast on raises/dismissals without diffing rosters.
    def publish_hand_raise(user_id, raised:, raised_at: nil, reason: nil)
      participant_ids = Live::ParticipantTracker.user_ids(room.id)
      return if participant_ids.empty?

      MessageBus.publish(
        Live.room_channel(room.id),
        {
          type: "hand_raise",
          room_id: room.id,
          user_id: user_id,
          raised: raised,
          raised_at: raised_at,
          reason: reason,
        },
        user_ids: participant_ids,
      )
    end

    def publish_speak_invitation(user_id, invited:, inviter: nil, invited_at: nil, reason: nil)
      participant_ids = Live::ParticipantTracker.user_ids(room.id)
      return if participant_ids.empty?

      MessageBus.publish(
        Live.room_channel(room.id),
        {
          type: "speak_invitation",
          room_id: room.id,
          user_id: user_id,
          invited: invited,
          inviter_id: inviter&.id,
          inviter_username: inviter&.username,
          invited_at: invited_at,
          reason: reason,
        },
        user_ids: participant_ids,
      )
    end

    def publish_force_mute(user_id, muted_by: nil)
      MessageBus.publish(
        Live.room_channel(room.id),
        {
          type: "force_mute",
          room_id: room.id,
          user_id: user_id,
          muted_by_id: muted_by&.id,
          muted_by_username: muted_by&.username,
        },
        user_ids: [user_id],
      )
    end

    # Fire-and-forget: nothing is stored, so a client that misses one simply
    # never sees it float by.
    def publish_reaction(user, emoji)
      participant_ids = Live::ParticipantTracker.user_ids(room.id)
      return if participant_ids.empty?

      MessageBus.publish(
        Live.room_channel(room.id),
        {
          type: "reaction",
          room_id: room.id,
          user_id: user.id,
          username: user.username,
          emoji: emoji,
        },
        user_ids: participant_ids,
      )
    end

    private

    attr_reader :room

    def room_message_bus_targets
      targets = room.message_bus_targets
      # An untargeted publish already reaches everyone; merging user_ids into
      # it would restrict delivery to just those users.
      return targets if targets.blank?

      participant_ids = Live::ParticipantTracker.user_ids(room.id)
      return targets if participant_ids.empty?

      targets.merge(user_ids: Array(targets[:user_ids] || []) | participant_ids)
    end
  end
end
