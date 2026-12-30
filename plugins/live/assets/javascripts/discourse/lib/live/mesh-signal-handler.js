import liveLog from "discourse/plugins/live/discourse/lib/live/logger";
import PeerManager from "./peer-manager.js";
import { iceUfrag } from "./sdp-utils.js";
import { participantCanSpeak } from "./stage-roles.js";

// Handles incoming mesh WebRTC signals (offer/answer/candidate): glare
// resolution, ICE-restart detection, pending-candidate queueing, and the
// policies deciding whether a peer connection should exist at all.
export default class MeshSignalHandler {
  #peerManager;
  #signaling;
  #presencePending;
  #getCurrentUserId;
  #isActiveRoom;
  #getRoom;
  #isRoleChangeInProgress;
  #addProvisionalParticipant;
  #onOfferHandled;

  constructor({
    peerManager,
    signaling,
    presencePending,
    getCurrentUserId,
    isActiveRoom,
    getRoom,
    isRoleChangeInProgress,
    addProvisionalParticipant = () => {},
    onOfferHandled,
  }) {
    this.#peerManager = peerManager;
    this.#signaling = signaling;
    this.#presencePending = presencePending;
    this.#getCurrentUserId = getCurrentUserId;
    this.#isActiveRoom = isActiveRoom;
    this.#getRoom = getRoom;
    this.#isRoleChangeInProgress = isRoleChangeInProgress;
    this.#addProvisionalParticipant = addProvisionalParticipant;
    this.#onOfferHandled = onOfferHandled;
  }

  /**
   * @param {number} roomId
   * @param {number} remoteUserId
   * @param {object} [options]
   * @param {boolean} [options.allowReconnecting=true] - Whether a member the
   *   server lost contact with counts. They keep existing peers, but a new
   *   peer needs confirmed presence, as before they were listed.
   */
  shouldMaintainPeerConnection(
    roomId,
    remoteUserId,
    { allowReconnecting = true } = {}
  ) {
    if (!this.#isActiveRoom(roomId)) {
      return false;
    }

    const room = this.#getRoom(roomId);
    if (!room) {
      return false;
    }

    const participant = (room.active_participants || []).find(
      (entry) => Number(entry?.id) === Number(remoteUserId)
    );

    if (!participant || (participant.reconnecting && !allowReconnecting)) {
      return false;
    }

    if (room.room_type !== "stage") {
      return true;
    }

    const iCanSpeak = participantCanSpeak(room, this.#getCurrentUserId());
    const theyCanSpeak =
      participant.role === "moderator" || participant.role === "speaker";

    return iCanSpeak || theyCanSpeak;
  }

  // The relay batches one envelope per recipient (payload.events, in send
  // order); a single-event payload.data is still accepted for compatibility.
  async handle(roomId, payload) {
    const events = Array.isArray(payload.events)
      ? payload.events
      : payload.data
        ? [payload.data]
        : [];

    for (const data of events) {
      await this.#handleEvent(roomId, payload, data);
    }
  }

  // A relayed signal is server-attested proof the sender holds a live
  // participant session in this room: the server only relays for senders who
  // joined and only to recipients still present. The local roster
  // (active_participants) lags behind that relay when two peers join
  // near-simultaneously, so shouldMaintainPeerConnection can still be false at
  // the instant the offer arrives. Gating offers on the local roster silently
  // drops that legitimate first offer and strands the media connection (the
  // sender finishes gathering before we ever engage, so its candidates are
  // never re-sent). Honor early offers in non-stage rooms, where peering does
  // not depend on the sender's presence-derived speaker role. Stage rooms keep
  // strict gating for exactly that reason.
  #canEngageEarlyOffer(roomId) {
    if (!this.#isActiveRoom(roomId)) {
      return false;
    }
    const room = this.#getRoom(roomId);
    return !!room && room.room_type !== "stage";
  }

  // Whether we should set up / keep a peer for a signal of the given type.
  // Falls back to the implicit-presence rule above for offers.
  #shouldEngagePeer(roomId, remoteUserId, signalType, { hadPeer }) {
    if (
      this.shouldMaintainPeerConnection(roomId, remoteUserId, {
        allowReconnecting: hadPeer,
      })
    ) {
      return true;
    }
    return (
      (signalType === "offer" || signalType === "candidate") &&
      this.#canEngageEarlyOffer(roomId)
    );
  }

  async #handleEvent(roomId, payload, data) {
    const remoteUserId = Number(payload.sender_id);

    if (!Number.isFinite(remoteUserId) || remoteUserId <= 0) {
      return;
    }

    if (remoteUserId === this.#getCurrentUserId()) {
      return;
    }

    if (this.#isRoleChangeInProgress(roomId)) {
      return;
    }

    const hadPeer = this.#peerManager.has(roomId, remoteUserId);
    if (!hadPeer && data?.type === "candidate") {
      if (this.#canEngageEarlyOffer(roomId)) {
        this.#peerManager.queuePendingCandidate(
          roomId,
          remoteUserId,
          data.candidate
        );
      }
      return;
    }

    if (
      !hadPeer &&
      !this.#shouldEngagePeer(roomId, remoteUserId, data?.type, { hadPeer })
    ) {
      return;
    }

    liveLog.info(`[live] 📥 received signal from peer in room ${roomId}`);
    let pc = await this.#peerManager.create(roomId, remoteUserId);
    if (!pc) {
      return;
    }

    if (
      !this.#shouldEngagePeer(roomId, remoteUserId, data?.type, { hadPeer })
    ) {
      this.#peerManager.destroy(roomId, remoteUserId);
      return;
    }

    if (data.type === "offer") {
      this.#peerManager.clearOfferRetry(roomId, remoteUserId);
      if (
        !this.shouldMaintainPeerConnection(roomId, remoteUserId, {
          allowReconnecting: hadPeer,
        })
      ) {
        this.#presencePending.mark(roomId, remoteUserId);
        // Media may flow before the roster broadcast lands; render the
        // server-serialized sender immediately so nobody receives audio while
        // invisible. The next roster broadcast reconciles it.
        if (payload.sender) {
          this.#addProvisionalParticipant(roomId, payload.sender);
        }
      }

      // If the remote restarted its ICE session — it left and rejoined, so its
      // offer carries fresh ICE credentials — renegotiating on the old, dead
      // transport won't recover. Tear the stale peer down and rebuild it so ICE
      // starts clean. Detected by a changed ice-ufrag vs our current remote
      // description; a merely resent offer keeps the same ufrag and is left
      // alone. Skip while mid-glare (have-local-offer), which the block below
      // already resolves.
      if (pc.signalingState !== "have-local-offer") {
        const priorUfrag = iceUfrag(pc.remoteDescription?.sdp);
        const incomingUfrag = iceUfrag(data.sdp);
        if (priorUfrag && incomingUfrag && priorUfrag !== incomingUfrag) {
          liveLog.info("[live] remote ICE restart from peer; recreating peer");
          this.#peerManager.destroy(roomId, remoteUserId, {
            keepCandidatesForUfrag: incomingUfrag,
          });
          pc = await this.#peerManager.create(roomId, remoteUserId);
          if (!pc) {
            return;
          }
        }
      }

      if (pc.signalingState === "have-local-offer") {
        if (this.#getCurrentUserId() < remoteUserId) {
          // Safari can leave the remote microphone muted when it answers on
          // a connection whose own offer was rolled back, so answer on a
          // fresh one. Candidates queued so far belong to the incoming offer.
          liveLog.info("[live] glare detected, recreating peer to answer");
          this.#peerManager.destroy(roomId, remoteUserId, {
            keepPendingCandidates: true,
          });
          pc = await this.#peerManager.create(roomId, remoteUserId);
          if (!pc) {
            return;
          }
        } else {
          liveLog.info(
            "[live] glare detected, ignoring remote offer from peer"
          );
          return;
        }
      }

      this.#peerManager.clearPeerRestart(roomId, remoteUserId);

      try {
        await pc.setRemoteDescription(new RTCSessionDescription(data));
        const room = this.#getRoom(roomId);
        const canPublish =
          !room || participantCanSpeak(room, this.#getCurrentUserId());
        PeerManager.alignMicTransceiverForAnswer(pc, { canPublish });
        PeerManager.alignVideoTransceiverForAnswer(pc, { canPublish });
        PeerManager.alignScreenAudioTransceiverForAnswer(pc, { canPublish });
        PeerManager.alignScreenVideoTransceiverForAnswer(pc, { canPublish });
        await this.#peerManager.flushPendingCandidates(
          roomId,
          remoteUserId,
          pc
        );
        const answer = await pc.createAnswer();
        await pc.setLocalDescription(answer);
        this.#signaling.send(roomId, remoteUserId, answer).catch(() => {
          liveLog.warn("[live] failed to send answer");
        });

        await this.#onOfferHandled(roomId);
      } catch {
        liveLog.warn("[live] failed to handle offer from peer");
      }
    } else if (data.type === "answer") {
      this.#peerManager.clearOfferRetry(roomId, remoteUserId);

      if (pc.signalingState !== "have-local-offer") {
        if (
          pc.signalingState === "stable" &&
          pc.connectionState !== "connected"
        ) {
          const priorUfrag = iceUfrag(pc.remoteDescription?.sdp);
          const incomingUfrag = iceUfrag(data.sdp);
          if (priorUfrag && incomingUfrag && priorUfrag !== incomingUfrag) {
            liveLog.warn(
              "[live] answer ufrag mismatch in stable state; restarting peer"
            );
            this.#peerManager.scheduleRestart(roomId, remoteUserId, {
              immediate: true,
            });
            return;
          }
        }

        liveLog.warn(
          `[live] ignoring answer in state ${pc.signalingState} from peer`
        );
        return;
      }

      try {
        await pc.setRemoteDescription(new RTCSessionDescription(data));
        this.#peerManager.clearPeerRestart(roomId, remoteUserId);
        await this.#peerManager.flushPendingCandidates(
          roomId,
          remoteUserId,
          pc
        );
      } catch {
        liveLog.warn("[live] failed to handle answer from peer");
      }
    } else if (data.type === "candidate") {
      this.#peerManager.clearOfferRetry(roomId, remoteUserId);

      if (!pc.remoteDescription) {
        this.#peerManager.queuePendingCandidate(
          roomId,
          remoteUserId,
          data.candidate
        );
        return;
      }

      try {
        await pc.addIceCandidate(new RTCIceCandidate(data.candidate));
      } catch {
        liveLog.warn("[live] failed to add ICE candidate from peer");
      }
    }
  }
}
