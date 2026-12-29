# frozen_string_literal: true

module Live
  class RoomsController < ApplicationController
    # Signal budgets are accounted in relayed events (not HTTP requests), so a
    # legitimate full-room Trickle ICE burst — one offer plus batched
    # candidates to every peer, with headroom for an ICE restart — passes
    # while sustained signaling beyond it is rejected before any MessageBus
    # work happens.
    SIGNAL_REQUESTS_PER_USER = 30 # per 10 seconds
    SIGNAL_EVENTS_PER_USER_PER_MINUTE = 5_000
    SIGNAL_EVENTS_PER_ROOM_PER_MINUTE = 100_000
    # Bounds what one member keeps in Redis to this budget times the signal
    # backlog age. A many-address client joining a full mesh room stays well
    # under it.
    SIGNAL_BYTES_PER_USER_PER_MINUTE = 4.megabytes

    # Generous enough for a burst of applause, low enough that one user can't
    # flood every participant's MessageBus.
    REACTIONS_PER_USER = 15 # per 10 seconds

    STATE_FIELDS = %i[muted deafened video screen watching transcribing recording_locally]

    # Anonymous visitors may browse the directory; the guardian still limits the
    # listing to public rooms, and only when access is open to everyone.
    skip_before_action :ensure_logged_in, only: :index

    before_action :load_room,
                  only: %i[
                    show
                    update
                    destroy
                    join
                    leave
                    participants
                    signal
                    chat_session
                    ensure_chat_session
                    chat_message
                    kick
                    invite_agent
                    flag
                    heartbeat
                    toggle_mute
                    state
                    livekit_token
                    start_recording
                    stop_recording
                    create_ingress
                    destroy_ingress
                    request_to_speak
                    withdraw_request_to_speak
                    invite_to_speak
                    withdraw_speak_invitation
                    accept_speak_invitation
                    step_down
                    mute_participant
                    reaction
                  ]

    def index
      Live::DefaultRoomSeeder.ensure!

      # Capture before the room snapshot so a concurrent event is replayed rather than skipped.
      index_message_bus_last_id = MessageBus.last_id(Live.room_index_channel)
      rooms =
        Live::Room
          .visible_to(guardian)
          .includes(:room_memberships)
          .order(:created_at, :id)
          .select { |room| guardian.can_see_live_room?(room) }
      directory_entries = Live::RoomDirectoryPreloader.preload(rooms)
      chat_rooms =
        rooms.select do |room|
          entry = directory_entries[room.id]
          guardian.can_manage_live_room?(room) ||
            entry&.participant_users&.any? { |participant| participant.id == current_user&.id }
        end
      chat_availability = rooms.to_h { |room| [room.id, false] }
      chat_availability.merge!(Live::ChatSession.available_for_rooms(chat_rooms, guardian))

      render_json_dump(
        rooms:
          serialize_data(
            rooms,
            Live::RoomSerializer,
            directory_entries: directory_entries,
            chat_availability: chat_availability,
          ),
        can_create_room: guardian.can_create_live_room?,
        index_message_bus_last_id: index_message_bus_last_id,
      )
    end

    def show
      guardian.ensure_can_see_live_room!(@room)
      render_serialized @room, Live::RoomSerializer, root: :room, include_visit_count: true
    end

    def create
      guardian.ensure_can_create_live_room!

      # Ephemeral rooms are created by features on the user's behalf (with
      # their own TTL-based cap), not by the user — they don't count here.
      if current_user.live_rooms.persistent.count >= SiteSetting.live_max_rooms_per_user
        raise Discourse::InvalidParameters.new(I18n.t("live.errors.room_limit"))
      end

      room = Live::Room.new(room_params)
      room.creator = current_user

      if room.save
        Live::DirectoryBroadcaster.broadcast(action: :created, room: room)
        Live::BadgeGranterHooks.on_room_create(current_user)
        render_serialized room, Live::RoomSerializer, root: :room
      else
        render_json_error room
      end
    end

    def update
      guardian.ensure_can_manage_live_room!(@room)

      if @room.update(room_params)
        Live::StageRoles.sync_room_type_change!(@room) if @room.saved_change_to_room_type?
        if @room.saved_change_to_video_enabled?(from: true, to: false)
          Live::IngressManager.stop_for_room!(@room)
        end
        Live::DirectoryBroadcaster.broadcast(action: :updated, room: @room)
        Live::ParticipantEvictor.evict_unauthorized!(@room)
        if @room.saved_change_to_public? ||
             (@room.saved_change_to_name? && @room.public? && !@room.ephemeral?)
          Live::UserStatusManager.refresh_room_statuses(@room)
        end
        render_serialized @room, Live::RoomSerializer, root: :room
      else
        render_json_error @room
      end
    end

    def destroy
      guardian.ensure_can_delete_live_room!(@room)
      # Built before the destroy so the broadcast still targets the members
      # whose memberships the destroy cascades away.
      broadcaster = Live::DirectoryBroadcaster.new(@room, :destroyed)
      @room.destroy!
      broadcaster.broadcast
      Live::IngressManager.stop_for_room!(@room, clear_screen_state: false)
      Live::Livekit::RoomServiceClient.delete_room(@room)
      Live::ParticipantTracker.clear_transport_pin(@room.id)
      render json: success_json
    end

    def join
      guardian.ensure_can_join_live_room!(@room)
      RateLimiter.new(current_user, "live-joins", 30, 1.minute).performed!

      # A repeated join carrying the live participant session (a UI retry, a
      # duplicated request) refreshes the existing grant instead of re-running
      # join side effects: no session rotation, no second analytics session,
      # no badge/invite re-fires, no roster rebroadcast.
      if repeat_join?
        transport = Live::ParticipantTracker.pinned_transport(@room.id) || "mesh"

        livekit = nil
        if transport == "livekit"
          livekit = mint_livekit_payload
          if livekit.nil?
            return(render_json_error(I18n.t("live.errors.livekit_unavailable"), status: 503))
          end
        end

        Live::ParticipantTracker.add(@room.id, current_user.id)
        Live::ParticipantTracker.refresh_participant_session(@room.id, current_user.id)
        Live::ParticipantTracker.refresh_transport_pin(@room.id)

        payload = {
          transport: transport,
          participant_session_id: params[:participant_session_id],
          signal_message_bus_last_id: MessageBus.last_id(Live.room_signal_channel(@room.id)),
          ice: Live::IceConfig.payload(current_user),
          room:
            Live::RoomSerializer.new(
              @room,
              scope: guardian,
              root: false,
              include_visit_count: true,
            ).as_json,
        }
        payload[:livekit] = livekit if livekit
        return render json: payload
      end

      # Resolved before presence is added, so a LiveKit failure rejects the
      # join without leaving the user in the roster.
      transport = Live::ParticipantTracker.pinned_transport(@room.id)
      transport ||= Live::Livekit.available_for?(@room) ? "livekit" : "mesh"

      livekit = nil
      if transport == "livekit"
        livekit = mint_livekit_payload

        if livekit.nil?
          # Fall back to mesh only when explicitly enabled and the room is
          # empty — an occupied LiveKit room must never be split, and silent
          # degradation hides outages from ops.
          if SiteSetting.live_livekit_mesh_fallback &&
               Live::ParticipantTracker.human_user_ids(@room.id).empty?
            Live::AgentManager.evict_agents_in_room!(@room)
            transport = "mesh"
          else
            return(render_json_error(I18n.t("live.errors.livekit_unavailable"), status: 503))
          end
        end
      end

      transport = Live::ParticipantTracker.pin_transport!(@room.id, transport)

      # A concurrent first join can win the pin race with a different
      # transport (e.g. settings changed between the two resolutions) —
      # the pin is authoritative.
      if transport == "livekit" && livekit.nil?
        livekit = mint_livekit_payload
        if livekit.nil?
          return(render_json_error(I18n.t("live.errors.livekit_unavailable"), status: 503))
        end
      end
      livekit = nil if transport == "mesh"

      Live::ParticipantTracker.clear_left(@room.id, current_user.id)

      admission =
        Live::ParticipantTracker.add_within_capacity(
          @room.id,
          current_user.id,
          @room.effective_max_participants,
        )
      return render_json_error(I18n.t("live.errors.room_full"), status: 422) if admission == :full

      # A joiner already in the roster but without the live session proof (a
      # reloaded tab, a second device — or a client replaying this endpoint)
      # takes over the existing grant rather than re-running first-join side
      # effects: the session still rotates so the new tab gains signaling
      # authority, but the open analytics row is reused and badge/invite
      # hooks don't re-fire. Otherwise every replayed join is a free
      # analytics insert and roster broadcast.
      takeover = admission == :existing
      previous_metadata =
        (
          if takeover
            Live::ParticipantTracker.get_metadata(@room.id, current_user.id)
          else
            {}
          end
        )

      # Read before the session exists: peers can only signal a member who has
      # one, so the client replays from here without missing the first offer.
      signal_message_bus_last_id = MessageBus.last_id(Live.room_signal_channel(@room.id))
      participant_session_id =
        Live::ParticipantTracker.create_participant_session!(@room.id, current_user.id)

      membership = @room.room_memberships.find_by(user_id: current_user.id)
      role = Live::StageRoles.effective_role(@room, current_user, membership: membership)
      metadata = { role: role, last_heartbeat_at: Time.now.to_f }
      metadata[:is_muted] = true if @room.stage? && !guardian.can_speak_in_live_room?(@room)

      if SiteSetting.live_analytics_enabled
        session = nil
        if previous_metadata[:session_id]
          session =
            Live::Session.find_by(
              id: previous_metadata[:session_id],
              user_id: current_user.id,
              room_id: @room.id,
              left_at: nil,
            )
        end
        session ||= Live::Session.create!(user: current_user, room: @room, joined_at: Time.current)
        metadata[:session_id] = session.id
      end

      metadata[:skip_status] = true if params[:skip_status].present?
      Live::ParticipantTracker.update_metadata(@room.id, current_user.id, metadata)

      if takeover
        Live::RoomBroadcaster.publish_participants_if_changed(@room)
      else
        Live::RoomBroadcaster.publish_participants(@room)

        participants = Live::ParticipantTracker.list(@room.id)
        Live::BadgeGranterHooks.on_join(current_user, @room, participants)

        if params[:invited_by].present?
          invite =
            Live::Invite.redeem!(
              room: @room,
              user: current_user,
              inviter_username: params[:invited_by],
            )
          Live::BadgeGranterHooks.on_invite_redeemed(invite) if invite
        end
      end

      # A join settles this room's pending invitation/call notifications: the
      # incoming-call modal, push notifications, and cached-room transitions
      # never pass through the user-menu click marking, so without this the
      # notification stays unread forever.
      mark_invitation_notifications_read!

      Live::UserStatusManager.set_live_status(current_user, @room) if params[:skip_status].blank?

      payload = {
        transport: transport,
        participant_session_id: participant_session_id,
        signal_message_bus_last_id: signal_message_bus_last_id,
        ice: Live::IceConfig.payload(current_user),
        room:
          Live::RoomSerializer.new(
            @room,
            scope: guardian,
            root: false,
            include_visit_count: true,
          ).as_json,
      }
      payload[:livekit] = livekit if livekit
      render json: payload
    end

    # Reissues a LiveKit access token for the reconnect ladder, which runs
    # precisely when the presence TTL may have lapsed — so this endpoint
    # re-adds presence itself (same authz as heartbeat) instead of requiring
    # it. 410 tells the client the room instance ended: stop the ladder,
    # tear down locally, and offer a rejoin.
    def livekit_token
      guardian.ensure_can_join_live_room!(@room)
      RateLimiter.new(current_user, "live-livekit-token", 10, 1.minute).performed!

      if Live::ParticipantTracker.pinned_transport(@room.id) != "livekit"
        return(render_json_error(I18n.t("live.errors.livekit_room_instance_ended"), status: 410))
      end

      # The reconnect ladder may have outlived presence, but it must still
      # claim a slot atomically before receiving a new LiveKit join token.
      admission =
        Live::ParticipantTracker.add_within_capacity(
          @room.id,
          current_user.id,
          @room.effective_max_participants,
        )
      return render_json_error(I18n.t("live.errors.room_full"), status: 422) if admission == :full

      # The reconnect ladder only runs while the client considers itself in the
      # call, so an admitted explicit token request voids any leave/kick tombstone.
      Live::ParticipantTracker.clear_left(@room.id, current_user.id)
      # The session may have expired along with the lapsed presence — mint a
      # fresh one so heartbeat/state keep working after the reconnect.
      participant_session_id =
        Live::ParticipantTracker.create_participant_session!(@room.id, current_user.id)
      metadata = Live::ParticipantTracker.get_metadata(@room.id, current_user.id)
      metadata[:last_heartbeat_at] = Time.now.to_f
      if admission == :added
        Live::StageRoles.reconcile_resumed_metadata!(@room, current_user, metadata)
      end
      Live::ParticipantTracker.update_metadata(@room.id, current_user.id, metadata)
      Live::ParticipantTracker.refresh_transport_pin(@room.id)
      Live::RoomBroadcaster.publish_participants_if_changed(@room)

      livekit = mint_livekit_payload
      if livekit.nil?
        return(render_json_error(I18n.t("live.errors.livekit_unavailable"), status: 503))
      end

      render json: livekit.merge(participant_session_id: participant_session_id)
    end

    def start_recording
      guardian.ensure_can_manage_live_room!(@room)
      room = @room
      user = current_user
      hijack do
        render json: { recording: Live::RecordingManager.start!(room, user) }
      rescue Live::RecordingManager::Error => e
        render_json_error(e.message, status: 422)
      end
    end

    def stop_recording
      guardian.ensure_can_manage_live_room!(@room)
      Live::RecordingManager.stop!(@room)
      head :no_content
    rescue Live::RecordingManager::Error => e
      render_json_error(e.message, status: 422)
    end

    def create_ingress
      guardian.ensure_can_join_live_room!(@room)
      ensure_participant_session!
      RateLimiter.new(current_user, "live-ingress-create", 10, 1.minute).performed!
      response.headers["Cache-Control"] = "no-store"

      unless guardian.can_use_live_ingress?(@room)
        return render_json_error(I18n.t("live.errors.ingress_not_allowed"), status: 403)
      end

      room = @room
      user = current_user
      hijack do
        response.headers["Cache-Control"] = "no-store"
        render json: { ingress: Live::IngressManager.start!(room, user) }
      rescue Live::IngressManager::ForbiddenError => e
        render_json_error(e.message, status: 403)
      rescue Live::IngressManager::Error => e
        render_json_error(e.message, status: 422)
      end
    end

    def destroy_ingress
      guardian.ensure_can_join_live_room!(@room)
      ensure_participant_session!
      clear_screen_state =
        if params.key?(:clear_screen_state)
          ActiveModel::Type::Boolean.new.cast(params[:clear_screen_state])
        else
          true
        end
      Live::IngressManager.stop_for_user!(
        @room,
        current_user.id,
        clear_screen_state: clear_screen_state,
        raise_on_failure: true,
      )
      head :no_content
    rescue Live::IngressManager::Error => e
      render_json_error(e.message, status: 422)
    end

    def leave
      guardian.ensure_can_join_live_room!(@room)

      # A leave from a stale tab — carrying a participant session that a newer
      # join has since superseded — must not tear down the presence and
      # session the newer tab now owns.
      if params[:participant_session_id].present? &&
           !Live::ParticipantTracker.valid_participant_session?(
             @room.id,
             current_user.id,
             params[:participant_session_id],
           )
        return head :no_content
      end

      session = Live::ParticipantEvictor.close_session(@room.id, current_user.id)
      Live::ParticipantTracker.mark_left(@room.id, current_user.id)
      Live::ParticipantTracker.remove(@room.id, current_user.id)
      Live::IngressManager.stop_for_user!(@room, current_user.id, clear_screen_state: false)
      if Live::ParticipantTracker.vacant?(@room.id)
        Live::IngressManager.stop_for_room!(@room, clear_screen_state: false)
        Live::StageRoles.clear_session_speakers!(@room)
        Live::AgentManager.evict_agents_in_room!(@room)
      end
      Live::UserStatusManager.clear_live_status(current_user)
      Live::RoomBroadcaster.publish_participants(@room)
      Live::BadgeGranterHooks.on_leave(current_user, session)
      head :no_content
    end

    def heartbeat
      guardian.ensure_can_join_live_room!(@room)

      # A beat already in flight when the user left (or was kicked) must not
      # resurrect their presence; only join/livekit_token re-establish it.
      return head :no_content if Live::ParticipantTracker.recently_left?(@room.id, current_user.id)

      ensure_participant_session!

      # A session can outlive presence (see participant_session_ttl), so a
      # beat resuming after an outage re-claims a slot like any admission.
      admission =
        Live::ParticipantTracker.add_within_capacity(
          @room.id,
          current_user.id,
          @room.effective_max_participants,
        )
      if admission == :full
        Live::ParticipantTracker.revoke_participant_session(@room.id, current_user.id)
        return render_json_error(I18n.t("live.errors.room_full"), status: 410)
      end
      Live::ParticipantTracker.refresh_participant_session(@room.id, current_user.id)

      metadata = Live::ParticipantTracker.get_metadata(@room.id, current_user.id)
      metadata[:last_heartbeat_at] = Time.now.to_f
      if admission == :added
        Live::StageRoles.reconcile_resumed_metadata!(@room, current_user, metadata)
        # Still connected to the SFU with the permissions of the old role.
        Live::Livekit::RoomServiceClient.update_participant(@room, current_user)
      end

      if params.key?(:idle_state)
        idle_state = params[:idle_state].to_s
        metadata[:idle_state] = idle_state if %w[active idle afk].include?(idle_state)
      end

      Live::ParticipantTracker.update_metadata(@room.id, current_user.id, metadata)
      Live::ParticipantTracker.refresh_transport_pin(@room.id)

      # Keep an in-progress chat session alive while someone is present, so it
      # only rolls over to a new thread once the room is idle AND empty.
      Live::ChatSession.touch!(@room)

      # Detect and broadcast any drift (idle change, or a participant whose TTL
      # lapsed after an abrupt disconnect) now that metadata is persisted.
      Live::RoomBroadcaster.publish_participants_if_changed(@room)

      if !metadata[:skip_status] && Live::UserStatusManager.live_status_active?(current_user)
        if metadata[:idle_state] == "afk"
          Live::UserStatusManager.set_afk_status(current_user, @room)
        else
          Live::UserStatusManager.set_live_status(current_user, @room)
        end
      end

      head :no_content
    end

    def participants
      guardian.ensure_can_join_live_room!(@room)
      participants, _resuming_ids = Live::RoomBroadcaster.roster(@room, guardian: guardian)
      render json: { participants: participants }
    end

    def state
      guardian.ensure_can_join_live_room!(@room)
      ensure_participant_session!
      RateLimiter.new(current_user, "live-room-state", 40, 10.seconds).performed!

      if STATE_FIELDS.none? { |field| params.key?(field) }
        raise Discourse::InvalidParameters.new(I18n.t("live.errors.state_change_required"))
      end

      bool = ActiveModel::Type::Boolean.new
      wants_unmute = params.key?(:muted) && !bool.cast(params[:muted])

      if wants_unmute && @room.stage? && !guardian.can_speak_in_live_room?(@room)
        raise Discourse::InvalidAccess.new(I18n.t("live.errors.listeners_cannot_unmute"))
      end

      wants_camera = params.key?(:video) && bool.cast(params[:video])
      wants_screen = params.key?(:screen) && bool.cast(params[:screen])

      if wants_camera && !guardian.can_publish_video_in_live_room?(@room)
        raise Discourse::InvalidAccess.new(I18n.t("live.errors.video_not_allowed"))
      end

      if wants_screen && !guardian.can_screen_share_in_live_room?(@room)
        raise Discourse::InvalidAccess.new(I18n.t("live.errors.screen_share_not_allowed"))
      end

      if wants_camera || wants_screen
        if video_publisher_count(@room, exclude_user_id: current_user.id) >=
             SiteSetting.live_video_max_publishers
          raise Discourse::InvalidParameters.new(I18n.t("live.errors.video_publisher_limit"))
        end
      end

      if params.key?(:recording_locally) && bool.cast(params[:recording_locally]) &&
           !guardian.can_record_live_locally?
        raise Discourse::InvalidAccess.new(I18n.t("live.errors.local_recording_not_allowed"))
      end

      metadata = Live::ParticipantTracker.get_metadata(@room.id, current_user.id)
      previous_metadata = metadata.dup
      metadata[:is_muted] = bool.cast(params[:muted]) if params.key?(:muted)
      metadata[:is_deafened] = bool.cast(params[:deafened]) if params.key?(:deafened)
      metadata[:is_video_on] = bool.cast(params[:video]) if params.key?(:video)
      metadata[:is_screen_sharing] = bool.cast(params[:screen]) if params.key?(:screen)
      metadata[:watching_video] = bool.cast(params[:watching]) if params.key?(:watching)
      metadata[:is_transcribing] = bool.cast(params[:transcribing]) if params.key?(:transcribing)
      if params.key?(:recording_locally)
        metadata[:is_recording_locally] = bool.cast(params[:recording_locally])
      end

      # A request that changes nothing must not become a full-roster
      # rebroadcast to every participant.
      return head :no_content if metadata == previous_metadata

      Live::ParticipantTracker.update_metadata(@room.id, current_user.id, metadata)

      Live::RoomBroadcaster.publish_participants(@room)

      head :no_content
    end

    alias toggle_mute state

    def invite_agent
      raise Discourse::InvalidAccess unless guardian.can_invite_live_agent?(@room)
      dispatch_id =
        Live::AgentDispatcher.dispatch!(room: @room, agent_name: params.require(:agent_name))
      render json: { dispatch_id: }, status: :created
    rescue Live::AgentManager::AuthorizationError
      render_json_error(I18n.t("live.errors.agent_dispatch_forbidden"), status: 403)
    rescue Live::AgentDispatcher::DispatchError
      render_json_error(I18n.t("live.errors.agent_dispatch_failed"), status: 503)
    end

    def kick
      guardian.ensure_can_manage_live_room!(@room)

      user_id = params.require(:user_id).to_i

      if user_id == current_user.id
        raise Discourse::InvalidParameters.new(I18n.t("live.errors.cannot_kick_self"))
      end

      if user_id == @room.creator_id
        raise Discourse::InvalidParameters.new(I18n.t("live.errors.cannot_kick_creator"))
      end

      Live::ParticipantEvictor.evict!(@room, user_id)

      head :no_content
    end

    def flag
      RateLimiter.new(current_user, "flag_live_user", 4, 1.minute).performed!

      permitted = params.permit(:user_id, :flag_type_id, :message)

      target_user = User.find_by(id: permitted[:user_id].to_i)
      raise Discourse::InvalidParameters.new(:user_id) if target_user.blank?

      # A room participant carries no implied context the way a post or chat
      # message does, so the free-form notify_moderators flag is the only one
      # that can be raised here.
      if permitted[:flag_type_id].to_i != ReviewableScore.types[:notify_moderators]
        raise Discourse::InvalidParameters.new(:flag_type_id)
      end

      raise Discourse::InvalidParameters.new(:message) if permitted[:message].blank?

      result =
        Live::ReviewQueue.new.flag_user(
          @room,
          target_user,
          guardian,
          permitted[:flag_type_id].to_i,
          message: permitted[:message],
        )

      if result[:success]
        render json: success_json
      else
        render_json_error(result[:errors])
      end
    end

    def request_to_speak
      guardian.ensure_can_request_to_speak_in_live_room!(@room)
      # The session (not the eventually-consistent roster) is what proves the
      # user is actually in the call.
      ensure_participant_session!

      remaining = Live::ParticipantTracker.hand_raise_cooldown_remaining(@room.id, current_user.id)
      if remaining > 0
        return(
          render_json_error(
            I18n.t("live.errors.speak_request_cooldown", count: remaining),
            status: 429,
          )
        )
      end

      if Live::ParticipantTracker.raise_hand(@room.id, current_user.id)
        raised_at =
          Live::ParticipantTracker.get_metadata(@room.id, current_user.id)[:hand_raised_at]
        Live::RoomBroadcaster.publish_hand_raise(
          @room,
          current_user.id,
          raised: true,
          raised_at: raised_at,
          reason: "raised",
        )
        Live::RoomBroadcaster.publish_participants(@room)
      end

      head :no_content
    end

    def withdraw_request_to_speak
      target_id = params[:user_id].present? ? params[:user_id].to_i : current_user.id

      if target_id == current_user.id
        guardian.ensure_can_join_live_room!(@room)
        ensure_participant_session!
      else
        # A moderator dismissing someone else's raised hand is a management
        # action and must not require the moderator to be in the call.
        guardian.ensure_can_manage_live_room!(@room)
      end

      if Live::ParticipantTracker.lower_hand(@room.id, target_id)
        reason = target_id == current_user.id ? "withdrawn" : "dismissed"
        if reason == "dismissed"
          Live::ParticipantTracker.set_hand_raise_cooldown(@room.id, target_id)
        end
        Live::RoomBroadcaster.publish_hand_raise(@room, target_id, raised: false, reason: reason)
        Live::RoomBroadcaster.publish_participants(@room)
      end

      head :no_content
    end

    def invite_to_speak
      guardian.ensure_can_manage_live_room!(@room)
      raise Discourse::InvalidParameters.new(:room_type) unless @room.stage?

      target_user = User.find_by(id: params.require(:user_id).to_i)
      raise Discourse::InvalidParameters.new(:user_id) if target_user.blank? || target_user.bot?

      if Live::ParticipantTracker.user_ids(@room.id).exclude?(target_user.id)
        raise Discourse::InvalidParameters.new(:user_id)
      end

      if target_user.guardian.can_speak_in_live_room?(@room)
        return render_json_error(I18n.t("live.errors.already_speaker"), status: 422)
      end

      invitation =
        Live::ParticipantTracker.set_speak_invitation(
          @room.id,
          target_user.id,
          inviter: current_user,
        )
      Live::RoomBroadcaster.publish_speak_invitation(
        @room,
        target_user.id,
        invited: true,
        inviter: current_user,
        invited_at: invitation[:invited_at],
        reason: "invited",
      )
      Live::RoomBroadcaster.publish_participants(@room)

      head :no_content
    end

    def withdraw_speak_invitation
      target_id = params[:user_id].present? ? params[:user_id].to_i : current_user.id

      if target_id == current_user.id
        guardian.ensure_can_join_live_room!(@room)
        ensure_participant_session!
      else
        guardian.ensure_can_manage_live_room!(@room)
      end

      if Live::ParticipantTracker.clear_speak_invitation(@room.id, target_id)
        reason = target_id == current_user.id ? "declined" : "withdrawn"
        Live::RoomBroadcaster.publish_speak_invitation(
          @room,
          target_id,
          invited: false,
          inviter: current_user,
          reason: reason,
        )
        Live::RoomBroadcaster.publish_participants(@room)
      end

      head :no_content
    end

    def accept_speak_invitation
      guardian.ensure_can_join_live_room!(@room)
      ensure_participant_session!
      raise Discourse::InvalidParameters.new(:room_type) unless @room.stage?

      if Live::ParticipantTracker.user_ids(@room.id).exclude?(current_user.id) ||
           Live::ParticipantTracker.speak_invitation(@room.id, current_user.id).blank?
        raise Discourse::InvalidAccess.new(
                :live_no_speak_invitation,
                nil,
                custom_message: "live.errors.no_speak_invitation",
              )
      end

      Live::StageRoles.grant_session_speaker!(@room, current_user)

      head :no_content
    end

    def step_down
      guardian.ensure_can_step_down_in_live_room!(@room)
      ensure_participant_session!

      Live::StageRoles.step_down!(@room, current_user)

      head :no_content
    end

    def mute_participant
      guardian.ensure_can_manage_live_room!(@room)

      target_id = params.require(:user_id).to_i
      raise Discourse::InvalidParameters.new(:user_id) if target_id == current_user.id

      target_user = User.find_by(id: target_id)
      raise Discourse::InvalidParameters.new(:user_id) if target_user.blank? || target_user.bot?

      Live::StageRoles.mute_participant!(@room, target_user, acting_user: current_user)

      head :no_content
    end

    def reaction
      guardian.ensure_can_join_live_room!(@room)
      ensure_participant_session!

      # Before validation, which may look the emoji up in shared caches.
      RateLimiter.new(current_user, "live-reactions", REACTIONS_PER_USER, 10.seconds).performed!

      emoji = params.require(:emoji)
      raise Discourse::InvalidParameters.new(:emoji) if !Live::Reactions.valid?(emoji)

      Live::RoomBroadcaster.publish_reaction(@room, current_user, emoji)

      head :no_content
    end

    def signal
      guardian.ensure_can_join_live_room!(@room)
      # Room eligibility alone is not enough: signaling authority comes from
      # the server-attested session minted by join, so an eligible user who
      # never joined can't reach anyone's media stack.
      ensure_participant_session!

      RateLimiter.new(current_user, "live-signals", SIGNAL_REQUESTS_PER_USER, 10.seconds).performed!

      # Defense in depth: LiveKit rooms never exchange WebRTC signals.
      if Live::ParticipantTracker.pinned_transport(@room.id) == "livekit"
        return(render_json_error(I18n.t("live.errors.livekit_no_signaling"), status: 422))
      end

      raw_payload = params[:payload]
      raw_payload = raw_payload.to_unsafe_h if raw_payload.respond_to?(:to_unsafe_h)
      if raw_payload.blank?
        raise Discourse::InvalidParameters.new(I18n.t("live.errors.missing_payload"))
      end

      messages = Live::SignalValidator.parse!(raw_payload, room: @room)
      if messages.blank?
        raise Discourse::InvalidParameters.new(I18n.t("live.errors.missing_payload"))
      end

      total_events = messages.sum { |message| message[:events].size }
      Live::ControlPlaneLimiter.perform!(
        "signal-events:user:#{current_user.id}",
        limit: SIGNAL_EVENTS_PER_USER_PER_MINUTE,
        period: 1.minute,
        weight: total_events,
      )
      Live::ControlPlaneLimiter.perform!(
        "signal-events:room:#{@room.id}",
        limit: SIGNAL_EVENTS_PER_ROOM_PER_MINUTE,
        period: 1.minute,
        weight: total_events,
      )
      Live::ControlPlaneLimiter.perform!(
        "signal-bytes:user:#{current_user.id}",
        limit: SIGNAL_BYTES_PER_USER_PER_MINUTE,
        period: 1.minute,
        weight: messages.sum { |message| message[:events].to_json.bytesize },
      )

      relay = Live::SignalRelay.new(@room)
      messages.each do |message|
        relay.publish!(
          from: current_user,
          recipient_id: message[:recipient_id],
          events: message[:events],
        )
      end

      head :no_content
    end

    # Returns the room's current live chat session (linked channel and active
    # thread) so the panel can render it. Does not create or change anything.
    def chat_session
      ensure_chat_available!
      render json: Live::ChatSession.state(@room)
    end

    # Prepares the room's chat session for the caller: rolls a stale session
    # over and follows them on the linked channel so chat's own message
    # endpoints accept their posts. Never creates a thread — that only happens
    # with the session's first message (see #chat_message); every later message
    # goes through chat's regular API, not through Live.
    def ensure_chat_session
      ensure_chat_available!
      render json: Live::ChatSession.start!(@room, current_user)
    end

    # Posts the session's opening message, creating the thread it roots. Only
    # called by a panel that sees no live thread; once one exists, messages go
    # through chat's own API instead.
    def chat_message
      ensure_chat_available!

      message_params = params.permit(:message, upload_ids: [])
      text = message_params[:message].to_s
      # We post through Chat::CreateMessage directly, which bypasses the
      # per-user flood limit + auto-silence that chat enforces in its own
      # controller — apply it here so this endpoint isn't a way around it.
      ::Chat::MessageRateLimiter.run!(current_user)
      render json:
               Live::ChatSession.post_message!(
                 @room,
                 current_user,
                 text,
                 upload_ids: message_params[:upload_ids] || [],
               )
    rescue Live::ChatSession::Error => e
      # The chat plugin rejected the message for a reason worth showing (a
      # duplicate, a too-long message, threading disabled, …) — surface it
      # instead of the generic 403 that an access error would produce.
      render_json_error(e.message, status: 422)
    end

    private

    def ensure_participant_session!
      if Live::ParticipantTracker.valid_participant_session?(
           @room.id,
           current_user.id,
           params[:participant_session_id],
         )
        return
      end

      # Sustained probing with a missing or stale session is cut off before it
      # can accumulate into free Redis/roster work.
      RateLimiter.new(current_user, "live-session-denied", 30, 1.minute).performed!

      raise Discourse::InvalidAccess.new(
              :live_participant_session_required,
              nil,
              custom_message: "live.errors.participant_session_required",
            )
    end

    def repeat_join?
      params[:participant_session_id].present? &&
        Live::ParticipantTracker.valid_participant_session?(
          @room.id,
          current_user.id,
          params[:participant_session_id],
        ) && Live::ParticipantTracker.user_ids(@room.id).include?(current_user.id)
    end

    def mark_invitation_notifications_read!
      notification_ids =
        current_user
          .notifications
          .where(notification_type: Notification.types[:live_invitation], read: false)
          .select { |notification| notification.data_hash[:room_id] == @room.id }
          .map(&:id)
      return if notification_ids.empty?

      Notification.read(current_user, notification_ids)
      current_user.publish_notifications_state
    end

    # Broad rescue is deliberate: a LiveKit problem must surface as the 503
    # handled by the callers, never as an opaque 500.
    def mint_livekit_payload
      token = Live::Livekit.mint_token(user: current_user, room: @room, guardian: guardian)
      { url: SiteSetting.live_livekit_url, token: token }
    rescue StandardError => e
      Rails.logger.error("[live-livekit] token mint failed for room #{@room.id}: #{e.class}")
      nil
    end

    def ensure_chat_available!
      guardian.ensure_can_join_live_room!(@room)
      unless Live::ChatSession.available_for?(@room, guardian)
        raise Discourse::InvalidAccess.new(
                :live_chat_unavailable,
                nil,
                custom_message: "live.errors.chat_unavailable",
              )
      end
      if Live::ParticipantTracker.user_ids(@room.id).exclude?(current_user.id)
        raise Discourse::InvalidAccess.new(
                :live_chat_requires_presence,
                nil,
                custom_message: "live.errors.chat_requires_presence",
              )
      end
    end

    def video_publisher_count(room, exclude_user_id: nil)
      Live::IngressManager.publisher_count(room, exclude_user_id: exclude_user_id)
    end

    def room_params
      permitted =
        params.require(:room).permit(
          :name,
          :slug,
          :description,
          :public,
          :max_participants,
          :room_type,
          :speak_requests_enabled,
          :video_enabled,
          :livekit_enabled,
          :chat_channel_id,
          :chat_idle_minutes,
          :max_quality_profile,
        )
      if permitted.key?(:room_type)
        permitted[:room_type] = Live::Room.room_type_from_name!(permitted[:room_type])
      end
      if permitted.key?(:max_quality_profile)
        permitted[:max_quality_profile] = Live::Room::QUALITY_PROFILES[
          permitted[:max_quality_profile].to_s
        ]
      end
      permitted
    end

    def load_room
      @room =
        Live::Room.find_by(id: params[:id]) ||
          Live::Room.find_by!(slug: params[:id] || params[:slug])
    end
  end
end
