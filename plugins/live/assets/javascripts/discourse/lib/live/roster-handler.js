import { i18n } from "discourse-i18n";
import liveLog from "discourse/plugins/live/discourse/lib/live/logger";
import {
  playHandRaisedSound,
  playUserJoinedSound,
  playUserLeftSound,
  stopCallSounds,
} from "./sound-effects.js";
import {
  participantCanSpeak,
  participantEntitledToMedia,
} from "./stage-roles.js";

// Handles the roster-shaped room messages ("participants", "role_change",
// "hand_raise"): diffing the roster into mesh peer create/destroy (or the
// livekit roster sync), rebuilding the call topology around stage role
// changes, and the join/leave/hand-raise user feedback.
export default class RosterHandler {
  #roleChangeInProgress = new Set();

  #peerManager;
  #signaling;
  #presencePending;
  #livekit;
  #toasts;
  #getCurrentUserId;
  #getChatSound;
  #getRoom;
  #isActiveRoom;
  #isConnectingRoom;
  #isShowingRoomPage;
  #isMeshRoom;
  #registerTrack;
  #getRemoteUserIds;
  #removeRemoteStream;
  #removeRemoteMedia;
  #removeAllRemoteStreams;
  #getLocalVideoKind;
  #syncVideoSenders;
  #stopLocalVideo;
  #getLocalStream;
  #acquireMicrophone;
  #setMicEnabled;
  #getPttEnabled;
  #stopLocalAudio;
  #ensureLocalAudioMonitor;
  #acceptSpeakInvitation;
  #declineSpeakInvitation;

  constructor({
    peerManager,
    signaling,
    presencePending,
    livekit,
    toasts,
    getCurrentUserId,
    getChatSound,
    getRoom,
    isActiveRoom,
    isConnectingRoom,
    isShowingRoomPage = () => false,
    isMeshRoom,
    registerTrack,
    getRemoteUserIds = () => [],
    removeRemoteStream,
    removeRemoteMedia = () => {},
    removeAllRemoteStreams,
    getLocalVideoKind,
    syncVideoSenders,
    stopLocalVideo,
    getLocalStream,
    acquireMicrophone,
    setMicEnabled,
    getPttEnabled = () => false,
    stopLocalAudio,
    ensureLocalAudioMonitor,
    acceptSpeakInvitation = () => {},
    declineSpeakInvitation = () => {},
  }) {
    this.#peerManager = peerManager;
    this.#signaling = signaling;
    this.#presencePending = presencePending;
    this.#livekit = livekit;
    this.#toasts = toasts;
    this.#getCurrentUserId = getCurrentUserId;
    this.#getChatSound = getChatSound;
    this.#getRoom = getRoom;
    this.#isActiveRoom = isActiveRoom;
    this.#isConnectingRoom = isConnectingRoom;
    this.#isShowingRoomPage = isShowingRoomPage;
    this.#isMeshRoom = isMeshRoom;
    this.#registerTrack = registerTrack;
    this.#getRemoteUserIds = getRemoteUserIds;
    this.#removeRemoteStream = removeRemoteStream;
    this.#removeRemoteMedia = removeRemoteMedia;
    this.#removeAllRemoteStreams = removeAllRemoteStreams;
    this.#getLocalVideoKind = getLocalVideoKind;
    this.#syncVideoSenders = syncVideoSenders;
    this.#stopLocalVideo = stopLocalVideo;
    this.#getLocalStream = getLocalStream;
    this.#acquireMicrophone = acquireMicrophone;
    this.#setMicEnabled = setMicEnabled;
    this.#getPttEnabled = getPttEnabled;
    this.#stopLocalAudio = stopLocalAudio;
    this.#ensureLocalAudioMonitor = ensureLocalAudioMonitor;
    this.#acceptSpeakInvitation = acceptSpeakInvitation;
    this.#declineSpeakInvitation = declineSpeakInvitation;
  }

  isRoleChangeInProgress(roomId) {
    return this.#roleChangeInProgress.has(roomId);
  }

  /**
   * @param {number} roomId
   * @param {object} payload - Roster broadcast from the server.
   * @param {object} [options]
   * @param {Set<number>} [options.offeringPeerIds] - Peers whose offer is
   *   already waiting to be handled, so a new peer answers it and does not
   *   send a competing offer.
   */
  async handleParticipants(roomId, payload, { offeringPeerIds } = {}) {
    const participants = payload.participants || [];
    const participantIds = new Set(
      participants.map((participant) => Number(participant.id))
    );
    // Members the server lost contact with but who can still resume: their
    // mesh media doesn't depend on the server, so it is left running.
    const resumingIds = new Set((payload.resuming_ids || []).map(Number));
    const currentUserId = this.#getCurrentUserId();

    liveLog.info(
      `[live] handleParticipants room=${roomId}, count=${participantIds.size}`
    );

    if (this.#roleChangeInProgress.has(roomId)) {
      return;
    }

    const room = this.#getRoom(roomId);
    const isStage = room?.room_type === "stage";
    const iCanSpeak = room ? participantCanSpeak(room, currentUserId) : true;

    let hasPeerLeft = false;
    let hasNewPeer = false;

    // Peer create/destroy and the presence-pending machinery are mesh-only;
    // other transports carry media outside the roster diff.
    if (this.#isMeshRoom(roomId)) {
      const peers = this.#peerManager.getRoomPeers(roomId);
      const existingPeerIds = new Set(peers?.keys() || []);

      peers?.forEach((pc, remoteUserId) => {
        if (!participantIds.has(remoteUserId)) {
          if (
            this.#presencePending.has(roomId, remoteUserId) ||
            resumingIds.has(remoteUserId)
          ) {
            return;
          }
          hasPeerLeft = true;
          this.#peerManager.destroy(roomId, remoteUserId);
        }
      });

      for (const participant of participants) {
        const participantId = Number(participant.id);
        if (!participantId || participantId <= 0) {
          continue;
        }
        if (participantId === currentUserId) {
          continue;
        }

        // The server lost contact with this member but kept their session
        // resumable: they stay on the roster flagged as reconnecting and an
        // existing peer keeps carrying media, but no new peer is created
        // toward a tab that may be gone, and a pending one isn't confirmed.
        if (participant.reconnecting) {
          continue;
        }

        if (isStage) {
          const theyCanSpeak =
            participant.role === "moderator" || participant.role === "speaker";
          const shouldConnect = iCanSpeak || theyCanSpeak;

          if (!shouldConnect) {
            if (this.#peerManager.has(roomId, participantId)) {
              this.#peerManager.destroy(roomId, participantId);
            }
            continue;
          }
        }

        if (!this.#peerManager.has(roomId, participantId)) {
          if (existingPeerIds.size > 0 || !this.#isConnectingRoom(roomId)) {
            hasNewPeer = true;
          }

          liveLog.info("[live] creating peer connection");

          await this.#createAndOfferPeer(roomId, participantId, {
            awaitOffer: offeringPeerIds?.has(participantId),
          });
        } else {
          this.#presencePending.clear(roomId, participantId);
        }
      }
    } else {
      ({ hasNewPeer, hasPeerLeft } = this.#livekit.syncRoster(
        roomId,
        participants
      ));
    }

    if (this.#isActiveRoom(roomId)) {
      if (hasNewPeer) {
        // If this client was ringing (caller waiting alone in a call room),
        // someone arriving means the call was answered.
        stopCallSounds();
        playUserJoinedSound(this.#getChatSound());
      } else if (hasPeerLeft) {
        playUserLeftSound(this.#getChatSound());
      }
    }

    this.#syncRemoteMediaTracks(roomId, participants);
    this.#dropDisallowedStreams(roomId, participants, {
      isStage,
      resumingIds,
    });
    this.#dropUnentitledMedia(roomId, participants);

    if (!this.#isMeshRoom(roomId)) {
      // Publisher-count changes move camera subscriptions between simulcast
      // layers.
      this.#livekit.sessionFor(roomId)?.updateSubscriberQuality();
    }

    if (this.#getLocalVideoKind()) {
      await this.#syncVideoSenders(roomId);
    }
  }

  async handleRoleChange(roomId, payload) {
    const targetUserId = Number(payload.user_id);
    const newRole = payload.role;

    if (targetUserId === this.#getCurrentUserId()) {
      await this.#handleOwnRoleChange(roomId, newRole);
    } else {
      this.#handlePeerRoleChange(roomId, targetUserId);
    }
  }

  handleHandRaise(roomId, payload) {
    const targetUserId = Number(payload.user_id);
    const isSelf = targetUserId === this.#getCurrentUserId();

    if (isSelf && !payload.raised && payload.reason === "dismissed") {
      this.#toasts.default({
        duration: "long",
        data: { message: i18n("live.stage.request_dismissed") },
      });
      return;
    }

    const room = this.#getRoom(roomId);
    if (!isSelf && payload.raised && room?.can_manage) {
      const participant = (room.active_participants || []).find(
        (p) => Number(p?.id) === targetUserId
      );
      if (participant) {
        if (this.#isActiveRoom(roomId)) {
          playHandRaisedSound(this.#getChatSound());
        }
        this.#toasts.default({
          duration: "long",
          data: {
            message: i18n("live.stage.hand_raised_toast", {
              username: participant.username,
            }),
          },
        });
      }
    }
  }

  handleSpeakInvitation(roomId, payload) {
    const targetUserId = Number(payload.user_id);
    const isSelf = targetUserId === this.#getCurrentUserId();

    if (isSelf && payload.invited) {
      if (this.#isActiveRoom(roomId)) {
        playHandRaisedSound(this.#getChatSound());
      }
      // The room page surfaces the invite in an inline banner with the same
      // actions. The call widget has no banner, so it still needs the toast.
      if (this.#isShowingRoomPage(roomId)) {
        return;
      }
      this.#toasts.default({
        duration: "extra-long",
        data: {
          message: i18n("live.stage.invited_to_speak_toast", {
            username: payload.inviter_username || "",
          }),
          actions: [
            {
              label: i18n("live.stage.join_stage"),
              class: "btn-primary",
              action: () => this.#acceptSpeakInvitation(roomId),
            },
            {
              label: i18n("live.stage.decline_invitation"),
              class: "btn-default",
              action: () => this.#declineSpeakInvitation(roomId),
            },
          ],
        },
      });
      return;
    }

    if (isSelf && !payload.invited && payload.reason === "withdrawn") {
      this.#toasts.default({
        duration: "long",
        data: { message: i18n("live.stage.invitation_withdrawn") },
      });
      return;
    }

    const room = this.#getRoom(roomId);
    if (
      !isSelf &&
      !payload.invited &&
      payload.reason === "declined" &&
      room?.can_manage
    ) {
      const participant = (room.active_participants || []).find(
        (p) => Number(p?.id) === targetUserId
      );
      if (participant) {
        this.#toasts.default({
          duration: "long",
          data: {
            message: i18n("live.stage.invitation_declined_toast", {
              username: participant.username,
            }),
          },
        });
      }
    }
  }

  async handleRoomTypeChange(roomId, newRoomType) {
    const room = this.#getRoom(roomId);
    if (!room) {
      return;
    }

    const canSpeakNow = participantCanSpeak(room, this.#getCurrentUserId());
    let toastKey = "live.stage.room_now_open";
    if (newRoomType !== "open") {
      toastKey = canSpeakNow
        ? "live.stage.room_now_stage_speaker"
        : "live.stage.room_now_stage";
    }

    // Someone else changed the room, so a listener who can now speak stays
    // off air: the microphone is only captured once they unmute themselves.
    await this.#reconfigureLocalMediaForRole(roomId, canSpeakNow, {
      acquireMicrophone: false,
      toastMessage: i18n(toastKey),
      toastType: newRoomType === "open" ? "success" : "default",
    });
  }

  // Captures and publishes a microphone that was not acquired on join, after
  // a room type change, or on a stage promotion. Leaves existing connections
  // untouched when capture fails. Resolves to whether the microphone is now
  // available.
  async acquireDeferredMicrophone(roomId) {
    if (!this.#getLocalStream() && !(await this.#acquireMicrophone())) {
      return false;
    }

    const room = this.#getRoom(roomId);
    const stillAllowed =
      this.#isActiveRoom(roomId) &&
      (!room || participantCanSpeak(room, this.#getCurrentUserId()));

    if (!stillAllowed) {
      this.#stopLocalAudio();
      this.#setMicEnabled(false);
      return false;
    }

    if (this.#isMeshRoom(roomId)) {
      this.#setMicEnabled(!this.#getPttEnabled());

      // Rebuilding the connections would also drop their data channels, so
      // it is only the fallback for a connection with no idle sender.
      const track = this.#getLocalStream().getAudioTracks()[0];
      if (!(await this.#peerManager.attachMicTrack(roomId, track))) {
        this.#reconnectAllPeers(roomId, { initiateImmediately: true });
      }
    } else if (!(await this.#publishMicrophone(roomId))) {
      // The capture is kept, so the next unmute only retries the publish.
      this.#setMicEnabled(false);
      this.#toasts.error({
        duration: "long",
        data: { message: i18n("live.room.mic_publish_failed") },
      });
      return false;
    } else {
      this.#setMicEnabled(!this.#getPttEnabled());
    }

    this.#ensureLocalAudioMonitor(roomId);
    return true;
  }

  async #publishMicrophone(roomId) {
    const session = this.#livekit.sessionFor(roomId);
    try {
      await session?.refreshPublications();
    } catch {
      liveLog.warn(
        `[live-livekit] failed to refresh publications after deferred microphone acquisition in room ${roomId}`
      );
    }
    return !!session?.microphonePublished;
  }

  #syncRemoteMediaTracks(roomId, participants) {
    for (const participant of participants || []) {
      const participantId = Number(participant?.id);
      if (!participantId || participantId === this.#getCurrentUserId()) {
        continue;
      }

      if (!participant.is_video_on && !participant.is_screen_sharing) {
        continue;
      }

      if (participant.is_video_on) {
        const track = this.#peerManager.remoteVideoTrack(roomId, participantId);
        if (track) {
          this.#registerTrack(roomId, participantId, track, [], null, {
            mediaKind: "camera",
          });
        }
      }

      // Screen video and audio dropped by a revoked entitlement never get
      // another ontrack once the right comes back.
      if (participant.is_screen_sharing) {
        const screenTrack = this.#peerManager.remoteScreenVideoTrack?.(
          roomId,
          participantId
        );
        if (screenTrack) {
          this.#registerTrack(roomId, participantId, screenTrack, [], null, {
            mediaKind: "screen",
          });
        } else {
          // Fallback for older single-video peers that carry screen share on
          // the primary video m-line.
          const track = this.#peerManager.remoteVideoTrack(
            roomId,
            participantId
          );
          if (track) {
            this.#registerTrack(roomId, participantId, track, [], null, {
              mediaKind: "camera",
            });
          }
        }

        const screenAudioTrack = this.#peerManager.remoteScreenAudioTrack?.(
          roomId,
          participantId
        );
        if (screenAudioTrack) {
          this.#registerTrack(roomId, participantId, screenAudioTrack);
        }
      }
    }
  }

  // Re-evaluates playing media against the fresh roster: a mesh participant
  // demoted to a role that cannot publish must stop being heard immediately,
  // even when the demotion arrives as a roster refresh rather than a
  // role_change message. The receive-side track policy stops new tracks;
  // this drops the ones already registered.
  #dropDisallowedStreams(roomId, participants, { isStage, resumingIds }) {
    if (!isStage || !this.#isMeshRoom(roomId)) {
      return;
    }

    const allowedToPublish = new Set(
      participants
        .filter(
          (participant) =>
            participant.role === "moderator" || participant.role === "speaker"
        )
        .map((participant) => Number(participant.id))
    );
    // A resuming member the roster lists carries their current role; only one
    // left out of it keeps its media unchecked until it returns.
    const listedIds = new Set(
      participants.map((participant) => Number(participant.id))
    );

    for (const userId of this.#getRemoteUserIds(roomId)) {
      const unlistedResuming =
        resumingIds.has(userId) && !listedIds.has(userId);
      if (!allowedToPublish.has(userId) && !unlistedResuming) {
        this.#removeRemoteStream(roomId, userId);
      }
    }
  }

  // The receive-side policy refuses new tracks; this drops the camera or
  // screen media of a mesh sender whose entitlement was revoked while it
  // played. Only a lost entitlement counts — a sender who merely stopped
  // publishing keeps its idle tracks for the next time it starts.
  #dropUnentitledMedia(roomId, participants) {
    if (!this.#isMeshRoom(roomId)) {
      return;
    }

    for (const participant of participants || []) {
      const participantId = Number(participant?.id);
      if (!participantId || participantId === this.#getCurrentUserId()) {
        continue;
      }

      if (!participantEntitledToMedia(participant)) {
        this.#removeRemoteMedia(roomId, participantId);
      } else if (
        !participantEntitledToMedia(participant, { screenOnly: true })
      ) {
        const hasDedicatedScreen = !!this.#peerManager.remoteScreenVideoTrack?.(
          roomId,
          participantId
        );
        // Legacy single-video peers carry their screen on the primary video
        // m-line when not publishing camera; drop that too if they lack a
        // dedicated screen slot.
        this.#removeRemoteMedia(roomId, participantId, {
          keepCamera: hasDedicatedScreen || !participant.is_screen_sharing,
        });
      } else if (!participant.can_publish_video) {
        this.#removeRemoteMedia(roomId, participantId, {
          keepScreenVideo: true,
          keepScreenAudio: true,
        });
      }
    }
  }

  async #handleOwnRoleChange(roomId, newRole) {
    const canSpeak = newRole === "speaker" || newRole === "moderator";
    await this.#reconfigureLocalMediaForRole(roomId, canSpeak, {
      toastMessage: i18n(
        canSpeak
          ? "live.stage.promoted_to_speaker"
          : "live.stage.demoted_to_listener"
      ),
      toastType: canSpeak ? "success" : "default",
    });
  }

  async #reconfigureLocalMediaForRole(
    roomId,
    canSpeak,
    { acquireMicrophone = true, toastMessage, toastType = "default" } = {}
  ) {
    // Block handleParticipants while we reconfigure the local stream,
    // so the subsequent "participants" broadcast doesn't create peers
    // before the mic is ready.
    this.#roleChangeInProgress.add(roomId);

    if (canSpeak) {
      if (!this.#getLocalStream()) {
        if (acquireMicrophone) {
          // The acquisition callback owns the user-facing failure feedback
          // (permission help modal or toast). A missing or blocked mic must
          // not leave the user stranded without peers — stay connected muted
          // so they can keep listening or share video/screen.
          const acquired = await this.#acquireMicrophone();
          if (!this.#isActiveRoom(roomId)) {
            if (acquired) {
              this.#stopLocalAudio();
            }
            this.#roleChangeInProgress.delete(roomId);
            return;
          }

          this.#setMicEnabled(acquired ? !this.#getPttEnabled() : false);
        } else {
          this.#setMicEnabled(false);
        }
      }

      if (this.#getLocalStream()) {
        this.#ensureLocalAudioMonitor(roomId);
      }

      if (toastMessage) {
        this.#toasts[toastType]({
          duration: "long",
          data: { message: toastMessage },
        });
      }
    } else {
      // Destroy all existing peers immediately on demotion. Mesh-only: on
      // other transports the media session survives a role change untouched,
      // so wiping the remote registry would silence everyone until they
      // republished.
      if (this.#isMeshRoom(roomId)) {
        this.#peerManager.destroyRoom(roomId);
        this.#removeAllRemoteStreams(roomId);
        this.#signaling.clearForRoom(roomId);
        this.#signaling.clearHttpQueue(roomId);
      }

      if (this.#getLocalVideoKind()) {
        await this.#stopLocalVideo();
      }
      this.#stopLocalAudio();
      this.#setMicEnabled(false);
      if (toastMessage) {
        this.#toasts[toastType]({
          duration: "long",
          data: { message: toastMessage },
        });
      }
    }

    this.#roleChangeInProgress.delete(roomId);

    // Rebuild peers now that the local stream is ready (or stopped).
    // Mesh-only: peer rebuilds are meaningless on other transports.
    if (this.#isMeshRoom(roomId)) {
      this.#reconnectAllPeers(roomId);
    } else {
      // The SFU connection survives the role change; just publish or release
      // the microphone to match the new role.
      try {
        await this.#livekit.sessionFor(roomId)?.refreshPublications();
      } catch {
        liveLog.warn(
          `[live-livekit] failed to refresh publications after a role change in room ${roomId}`
        );
      }
    }
  }

  #handlePeerRoleChange(roomId, userId) {
    // Destroy the stale peer; the subsequent "participants" broadcast
    // from the server will rebuild connections with the correct topology.
    if (this.#peerManager.has(roomId, userId)) {
      this.#peerManager.destroy(roomId, userId);
      this.#removeRemoteStream(roomId, userId);
    }
  }

  async #createAndOfferPeer(
    roomId,
    remoteUserId,
    { awaitOffer = false, initiateImmediately = false } = {}
  ) {
    await this.#peerManager.create(roomId, remoteUserId);
    if (
      !awaitOffer &&
      (initiateImmediately || this.#getCurrentUserId() <= remoteUserId)
    ) {
      await this.#peerManager.initiateOffer(roomId, remoteUserId);
    } else {
      this.#peerManager.scheduleOfferRetry(roomId, remoteUserId);
    }
  }

  #reconnectAllPeers(roomId, { initiateImmediately = false } = {}) {
    this.#peerManager.destroyRoom(roomId);
    this.#removeAllRemoteStreams(roomId);
    this.#signaling.clearForRoom(roomId);
    this.#signaling.clearHttpQueue(roomId);

    const room = this.#getRoom(roomId);
    if (!room) {
      return;
    }

    const participants = room.active_participants || [];
    const iCanSpeak = participantCanSpeak(room, this.#getCurrentUserId());

    for (const participant of participants) {
      const participantId = Number(participant?.id);
      // A rebuilt peer toward a reconnecting member can exhaust its offer
      // retries before they return, and an existing peer then stops the
      // roster from offering again once they do.
      if (
        !participantId ||
        participantId <= 0 ||
        participantId === this.#getCurrentUserId() ||
        participant.reconnecting
      ) {
        continue;
      }

      const theyCanSpeak = participantCanSpeak(room, participantId);
      const shouldConnect = iCanSpeak || theyCanSpeak;

      if (shouldConnect) {
        this.#createAndOfferPeer(roomId, participantId, {
          initiateImmediately,
        });
      }
    }
  }
}
