import liveLog from "discourse/plugins/live/discourse/lib/live/logger";
import { recordIceError } from "./connection-diagnostics.js";

// The screen-share audio m-line is pre-negotiated like the video one, but
// both audio transceivers on a connection report kind "audio", so the screen
// one is remembered per connection instead of being inferred from m-line
// order at every lookup.
const screenAudioTransceivers = new WeakMap();

// The microphone transceiver is remembered the same way, so a microphone
// captured after the connection was negotiated can be attached to it.
const micTransceivers = new WeakMap();

// Camera and screen-share video each have their own pre-negotiated video
// m-line so users can keep their camera on while sharing their screen. Both
// report kind "video", so each slot is remembered per connection.
const cameraVideoTransceivers = new WeakMap();
const screenVideoTransceivers = new WeakMap();

function isAssociated(transceiver) {
  return transceiver?.mid != null;
}

// Recent ICE candidate errors per connection, kept for connection diagnostics:
// they are the only signal that a STUN/TURN server rejected or never answered
// this peer's allocation.
const iceCandidateErrors = new WeakMap();

const DEFAULT_TIMING = {
  offerRetryBaseDelayMs: 400,
  maxOfferRetryDelayMs: 5000,
  restartImmediateDelayMs: 200,
  restartDisconnectedDelayMs: 1500,
  maxRestartDelayMs: 5000,
  // A healthy connect completes in ~1s (sub-second once ICE checks start).
  // With a relay-only transport there are no host/srflx fallback candidates,
  // so an initial negotiation race or a slow/failed relay allocation can
  // leave the peer stuck in "new" with nothing to fall back to — this timeout
  // is the only thing that rescues it via a restart. Keep it short so a stall
  // recovers in seconds rather than tens of seconds; the generous headroom
  // over a real connect avoids tearing down a peer that is merely still
  // connecting.
  connectionTimeoutMs: 8000,
  connectingTimeoutMs: 20000,
};

let timing = DEFAULT_TIMING;

// Tests race these wall-clock delays against their own progress, which flakes
// under CI load; overriding them keeps each test's timers either far out of
// its window or fast enough to await deterministically. Pass null to restore
// the defaults.
export function setPeerTimingForTesting(overrides) {
  timing = overrides ? { ...DEFAULT_TIMING, ...overrides } : DEFAULT_TIMING;
}

export default class PeerManager {
  static #maxRestartAttempts = 5;
  static #maxOfferRetries = 8;

  static peerKey(roomId, userId) {
    return `${roomId}:${userId}`;
  }

  // Prefer the transceiver associated with a negotiated m-line (mid set):
  // on the answerer side the connection can briefly hold pre-allocated
  // transceivers alongside the negotiated ones.
  static videoTransceiverFor(pc) {
    const tracked = cameraVideoTransceivers.get(pc);
    if (tracked && isAssociated(tracked)) {
      return tracked;
    }

    const videoTransceivers = pc
      .getTransceivers()
      .filter((transceiver) => transceiver.receiver?.track?.kind === "video");

    return (
      videoTransceivers.find(isAssociated) ?? tracked ?? videoTransceivers[0]
    );
  }

  static screenVideoTransceiverFor(pc) {
    return screenVideoTransceivers.get(pc) || null;
  }

  // Older single-video peers negotiate only the primary video m-line, leaving
  // the pre-allocated screen-video transceiver unassociated (mid null) while
  // the camera one has a mid. Before negotiation (or in fake PCs where mid is
  // unset on both) the dedicated screen slot is available.
  static hasNegotiatedScreenVideo(pc) {
    const screen = PeerManager.screenVideoTransceiverFor(pc);
    if (!screen) {
      return false;
    }

    const camera = PeerManager.videoTransceiverFor(pc);
    return !(isAssociated(camera) && !isAssociated(screen));
  }

  // Distinguishes camera vs screen-share video on incoming ontrack events,
  // including during setRemoteDescription(offer) on the answerer before
  // align*TransceiverForAnswer runs.
  static videoKindForTransceiver(pc, transceiver, receiver, track) {
    const transceivers = pc?.getTransceivers?.() || [];
    const target =
      transceiver ??
      transceivers.find(
        (entry) =>
          (receiver && entry.receiver === receiver) ||
          (track && entry.receiver?.track === track)
      );
    if (!target) {
      return "camera";
    }
    if (screenVideoTransceivers.get(pc) === target) {
      return "screen";
    }
    if (cameraVideoTransceivers.get(pc) === target) {
      return "camera";
    }

    const associatedVideo = transceivers.filter(
      (entry) => entry.receiver?.track?.kind === "video" && isAssociated(entry)
    );
    return associatedVideo.length >= 2 &&
      associatedVideo[associatedVideo.length - 1] === target
      ? "screen"
      : "camera";
  }

  static screenAudioTransceiverFor(pc) {
    return screenAudioTransceivers.get(pc) || null;
  }

  // The screen-share audio sender also carries kind "audio"; mic-wide
  // operations (voice quality, device switches) must only touch this one.
  static micSenderFor(pc) {
    const screenAudioSender = PeerManager.screenAudioTransceiverFor(pc)?.sender;
    return (
      pc
        .getSenders()
        .find(
          (sender) =>
            sender.track?.kind === "audio" && sender !== screenAudioSender
        ) ?? null
    );
  }

  // Per JSEP, applying a remote offer only reuses transceivers created via
  // addTrack — never the pre-allocated addTransceiver one — so the answerer
  // gets a fresh recvonly transceiver for the offered video m-line and could
  // never send video back. Called between setRemoteDescription(offer) and
  // createAnswer: flips the associated transceiver to sendrecv (the answer
  // then carries it, no renegotiation) and migrates any track off the now
  // orphaned pre-allocated transceiver.
  // Answerers whose server-side role cannot publish keep the m-line
  // receive-only: defense in depth on top of the receive-side track policy.
  static alignVideoTransceiverForAnswer(pc, { canPublish = true } = {}) {
    const videoTransceivers = pc
      .getTransceivers()
      .filter((transceiver) => transceiver.receiver?.track?.kind === "video");

    const associated = videoTransceivers.find(isAssociated);
    if (!associated) {
      return;
    }

    const direction = canPublish ? "sendrecv" : "recvonly";
    if (associated.direction !== direction) {
      associated.direction = direction;
    }

    const preallocated = cameraVideoTransceivers.get(pc);
    const screenPreallocated = screenVideoTransceivers.get(pc);
    const orphan =
      preallocated && preallocated !== associated && !isAssociated(preallocated)
        ? preallocated
        : videoTransceivers.find(
            (transceiver) =>
              transceiver !== associated &&
              transceiver !== screenPreallocated &&
              !isAssociated(transceiver)
          );
    const orphanTrack = orphan?.sender?.track;
    if (orphanTrack && !associated.sender.track) {
      associated.sender.replaceTrack(orphanTrack).catch(() => {
        liveLog.warn("[live] failed to migrate video track");
      });
      orphan.sender.replaceTrack(null).catch(() => {});
    }

    cameraVideoTransceivers.set(pc, associated);
  }

  // Same JSEP problem for the second video m-line carrying screen sharing:
  // the camera m-line always precedes the screen-video m-line, so among
  // associated video transceivers the screen one is the last.
  static alignScreenVideoTransceiverForAnswer(pc, { canPublish = true } = {}) {
    const associated = pc
      .getTransceivers()
      .filter(
        (transceiver) =>
          transceiver.receiver?.track?.kind === "video" &&
          isAssociated(transceiver)
      );

    // A single video m-line means the remote is an older client that doesn't
    // negotiate a dedicated screen-share video slot; leave the pre-allocated
    // transceiver idle.
    if (associated.length < 2) {
      return;
    }

    const screenTransceiver = associated[associated.length - 1];
    const direction = canPublish ? "sendrecv" : "recvonly";
    if (screenTransceiver.direction !== direction) {
      screenTransceiver.direction = direction;
    }

    const orphan = screenVideoTransceivers.get(pc);
    if (orphan && orphan !== screenTransceiver) {
      const orphanTrack = orphan.sender?.track;
      if (orphanTrack && !screenTransceiver.sender.track) {
        screenTransceiver.sender.replaceTrack(orphanTrack).catch(() => {
          liveLog.warn("[live] failed to migrate screen video track");
        });
        orphan.sender.replaceTrack(null).catch(() => {});
      }
    }

    screenVideoTransceivers.set(pc, screenTransceiver);
  }

  // Same JSEP problem as the video m-line, for a microphone m-line answered
  // without a local microphone: the fresh transceiver is receive-only, so a
  // microphone captured later could not be sent without renegotiating. Flips
  // it to sendrecv with an idle sender. The sender needs a stream: receivers
  // tell a microphone from screen audio by the track arriving with one.
  static alignMicTransceiverForAnswer(pc, { canPublish = true } = {}) {
    const associated = pc
      .getTransceivers()
      .find(
        (transceiver) =>
          transceiver.receiver?.track?.kind === "audio" &&
          transceiver.mid !== null
      );
    const preallocated = micTransceivers.get(pc);
    if (!associated || associated === preallocated) {
      return;
    }

    micTransceivers.set(pc, associated);

    if (!canPublish || typeof associated.sender?.setStreams !== "function") {
      return;
    }

    associated.direction = "sendrecv";
    associated.sender.setStreams(new MediaStream());

    const track = preallocated?.sender?.track;
    if (track && !associated.sender.track) {
      associated.sender.replaceTrack(track).catch(() => {
        liveLog.warn("[live] failed to migrate microphone track");
      });
      preallocated.sender.replaceTrack(null).catch(() => {});
    }
  }

  // Same JSEP problem as the video m-line, for the screen-audio one: the
  // answerer's pre-allocated transceiver is never reused, so the negotiated
  // transceiver must be flipped to sendrecv and adopted as the screen-audio
  // slot. The mic m-line always precedes the screen-audio m-line (the mic
  // track is added before the pre-allocated transceivers, and fresh answerer
  // transceivers are created in m-line order), so among the audio
  // transceivers associated with an m-line the screen one is the last.
  static alignScreenAudioTransceiverForAnswer(pc, { canPublish = true } = {}) {
    const associated = pc
      .getTransceivers()
      .filter(
        (transceiver) =>
          transceiver.receiver?.track?.kind === "audio" &&
          transceiver.mid !== null
      );

    // A single audio m-line means the remote is an older client that doesn't
    // negotiate screen audio; leave the pre-allocated transceiver idle.
    if (associated.length < 2) {
      return;
    }

    const screenTransceiver = associated[associated.length - 1];
    const direction = canPublish ? "sendrecv" : "recvonly";
    if (screenTransceiver.direction !== direction) {
      screenTransceiver.direction = direction;
    }

    const orphan = screenAudioTransceivers.get(pc);
    if (orphan && orphan !== screenTransceiver) {
      const orphanTrack = orphan.sender?.track;
      if (orphanTrack && !screenTransceiver.sender.track) {
        screenTransceiver.sender.replaceTrack(orphanTrack).catch(() => {
          liveLog.warn("[live] failed to migrate screen audio track");
        });
        orphan.sender.replaceTrack(null).catch(() => {});
      }
    }

    screenAudioTransceivers.set(pc, screenTransceiver);
  }

  #peerConnections = new Map();
  #destroyed = false;
  #offerRetryTimers = new Map();
  #offerRetryAttempts = new Map();
  #peerReconnectTimers = new Map();
  #restartAttempts = new Map();
  #connectionTimeouts = new Map();
  #pendingCandidates = new Map();

  #getIceServers;
  #getIceTransportPolicy;
  #canPublishMedia;
  #getLocalStream;
  #getLocalVideoTrack;
  #getLocalScreenVideoTrack;
  #getLocalScreenAudioTrack;
  #sendSignal;
  #flushQueuedSignals;
  #onTrack;
  #clearSignalQueue;
  #onPeerDestroyed;
  #onPeerConnected;
  #shouldRestartPeer;
  #onFileChannel;

  constructor({
    getIceServers,
    getIceTransportPolicy = () => "all",
    canPublishMedia = () => true,
    getLocalStream,
    getLocalVideoTrack = () => null,
    getLocalScreenVideoTrack = () => null,
    getLocalScreenAudioTrack = () => null,
    sendSignal,
    flushQueuedSignals,
    onTrack,
    clearSignalQueue,
    onPeerDestroyed,
    onPeerConnected = () => {},
    shouldRestartPeer = () => true,
    onFileChannel = null,
  }) {
    this.#getIceServers = getIceServers;
    this.#getIceTransportPolicy = getIceTransportPolicy;
    this.#canPublishMedia = canPublishMedia;
    this.#getLocalStream = getLocalStream;
    this.#getLocalVideoTrack = getLocalVideoTrack;
    this.#getLocalScreenVideoTrack = getLocalScreenVideoTrack;
    this.#getLocalScreenAudioTrack = getLocalScreenAudioTrack;
    this.#sendSignal = sendSignal;
    this.#flushQueuedSignals = flushQueuedSignals;
    this.#onTrack = onTrack;
    this.#clearSignalQueue = clearSignalQueue;
    this.#onPeerDestroyed = onPeerDestroyed;
    this.#onPeerConnected = onPeerConnected;
    this.#shouldRestartPeer = shouldRestartPeer;
    this.#onFileChannel = onFileChannel;
  }

  has(roomId, userId) {
    const peers = this.#peerConnections.get(roomId);
    return peers?.has(userId) ?? false;
  }

  get(roomId, userId) {
    return this.#peerConnections.get(roomId)?.get(userId);
  }

  getRoomPeers(roomId) {
    return this.#peerConnections.get(roomId);
  }

  remoteVideoTrack(roomId, userId) {
    const pc = this.get(roomId, userId);
    if (!pc) {
      return null;
    }

    return PeerManager.videoTransceiverFor(pc)?.receiver?.track || null;
  }

  remoteScreenVideoTrack(roomId, userId) {
    const pc = this.get(roomId, userId);
    if (!pc || !PeerManager.hasNegotiatedScreenVideo(pc)) {
      return null;
    }

    return PeerManager.screenVideoTransceiverFor(pc)?.receiver?.track || null;
  }

  remoteScreenAudioTrack(roomId, userId) {
    const pc = this.get(roomId, userId);
    if (!pc) {
      return null;
    }

    return PeerManager.screenAudioTransceiverFor(pc)?.receiver?.track || null;
  }

  // Recovery bookkeeping for one peer, so diagnostics can tell a peer that is
  // still retrying from one that exhausted its restarts and gave up.
  diagnosticsFor(roomId, remoteUserId) {
    const key = PeerManager.peerKey(roomId, remoteUserId);
    const pc = this.get(roomId, remoteUserId);

    return {
      restartAttempts: this.#restartAttempts.get(key) || 0,
      maxRestartAttempts: PeerManager.#maxRestartAttempts,
      restartScheduled: this.#peerReconnectTimers.has(key),
      offerRetryAttempts: this.#offerRetryAttempts.get(key) || 0,
      maxOfferRetries: PeerManager.#maxOfferRetries,
      pendingCandidates: this.#pendingCandidates.get(key)?.length || 0,
      iceCandidateErrors: (pc && iceCandidateErrors.get(pc)) || [],
    };
  }

  allPeerConnections() {
    return this.#peerConnections;
  }

  micSendersFor(roomId) {
    const senders = [];
    for (const [, pc] of this.#peerConnections.get(roomId) || []) {
      const sender = PeerManager.micSenderFor(pc);
      if (sender?.track) {
        senders.push(sender);
      }
    }
    return senders;
  }

  // Attaches a microphone captured after the room's connections were set up
  // to their idle microphone senders. Returns false, leaving every connection
  // untouched, when one of them cannot send it without renegotiating.
  async attachMicTrack(roomId, track) {
    const senders = [];
    for (const [, pc] of this.#peerConnections.get(roomId) || []) {
      const transceiver = micTransceivers.get(pc);
      if (transceiver?.direction !== "sendrecv") {
        return false;
      }
      senders.push(transceiver.sender);
    }

    for (const sender of senders) {
      try {
        await sender.replaceTrack(track);
      } catch {
        liveLog.warn("[live] failed to attach microphone track on peer");
      }
    }
    return true;
  }

  async replaceMicTrack(newTrack) {
    for (const [, peers] of this.#peerConnections) {
      for (const [, pc] of peers) {
        const sender = PeerManager.micSenderFor(pc);
        if (sender) {
          try {
            await sender.replaceTrack(newTrack);
          } catch {
            liveLog.warn("[live] failed to replace track on peer");
          }
        }
      }
    }
  }

  async create(roomId, remoteUserId) {
    if (this.#destroyed) {
      return null;
    }

    let roomPeers = this.#peerConnections.get(roomId);
    if (!roomPeers) {
      roomPeers = new Map();
      this.#peerConnections.set(roomId, roomPeers);
    }

    if (roomPeers.has(remoteUserId)) {
      return roomPeers.get(remoteUserId);
    }

    // Both ends are Live clients, so BUNDLE is always accepted. Without
    // max-bundle each m-line gathers its own candidates before the answer,
    // multiplying what a many-address client must signal to every peer.
    const pc = new RTCPeerConnection({
      bundlePolicy: "max-bundle",
      iceServers: this.#getIceServers(),
      iceTransportPolicy: this.#getIceTransportPolicy(),
    });
    roomPeers.set(remoteUserId, pc);

    // Reserve SCTP in the initial SDP: signaling cannot renegotiate later.
    // Both ends use the same explicitly negotiated reliable, ordered stream.
    if (this.#onFileChannel) {
      const channel = pc.createDataChannel("live-file-transfer", {
        negotiated: true,
        id: 0,
        ordered: true,
      });
      this.#onFileChannel(
        roomId,
        remoteUserId,
        channel,
        () => pc.sctp?.maxMessageSize
      );
    }

    // The microphone m-line always comes first, so a remote microphone never
    // lands on the screen-audio slot. Without a local microphone its sender
    // idles, like the video one, until a microphone is captured.
    const canPublish = this.#canPublishMedia(roomId);
    const localStream = this.#getLocalStream();
    const localTracks = localStream?.getTracks?.() || [];
    if (localTracks.length) {
      for (const track of localTracks) {
        const sender = pc.addTrack(track, localStream);
        micTransceivers.set(
          pc,
          pc
            .getTransceivers()
            .find((transceiver) => transceiver.sender === sender)
        );
      }
    } else {
      micTransceivers.set(
        pc,
        pc.addTransceiver("audio", {
          direction: canPublish ? "sendrecv" : "recvonly",
          streams: canPublish ? [new MediaStream()] : [],
        })
      );
    }

    // The camera video m-line is negotiated up-front so that turning a camera
    // on later is a plain replaceTrack with no renegotiation — the signaling
    // layer only supports one-shot negotiation at peer setup. An idle sender
    // transmits nothing. When the local role cannot publish (stage listener)
    // the m-line is receive-only; a promotion rebuilds all peers, so the
    // direction never needs to change on a live connection.
    const videoTransceiver = pc.addTransceiver("video", {
      direction: canPublish ? "sendrecv" : "recvonly",
    });
    cameraVideoTransceivers.set(pc, videoTransceiver);
    const videoTrack = this.#getLocalVideoTrack(roomId, remoteUserId);
    if (videoTrack) {
      videoTransceiver.sender.replaceTrack(videoTrack).catch(() => {
        liveLog.warn("[live] failed to attach video track");
      });
    }

    // A second audio m-line, pre-negotiated for the same reason as video,
    // carries tab/system audio during a screen share. It stays separate from
    // the mic m-line so voice mute/PTT and receiver-side speaking detection
    // never touch content audio.
    const screenAudioTransceiver = pc.addTransceiver("audio", {
      direction: canPublish ? "sendrecv" : "recvonly",
    });
    screenAudioTransceivers.set(pc, screenAudioTransceiver);
    const screenAudioTrack = this.#getLocalScreenAudioTrack(
      roomId,
      remoteUserId
    );
    if (screenAudioTrack) {
      screenAudioTransceiver.sender.replaceTrack(screenAudioTrack).catch(() => {
        liveLog.warn("[live] failed to attach screen audio track");
      });
    }

    // A second video m-line, pre-negotiated for the same reason as camera
    // video and screen audio, carries screen sharing independently so a user
    // can keep their camera running while sharing their screen.
    const screenVideoTransceiver = pc.addTransceiver("video", {
      direction: canPublish ? "sendrecv" : "recvonly",
    });
    screenVideoTransceivers.set(pc, screenVideoTransceiver);
    const screenVideoTrack = this.#getLocalScreenVideoTrack(
      roomId,
      remoteUserId
    );
    if (screenVideoTrack) {
      screenVideoTransceiver.sender.replaceTrack(screenVideoTrack).catch(() => {
        liveLog.warn("[live] failed to attach screen video track");
      });
    }

    pc.ontrack = (event) => {
      const options =
        event.track?.kind === "video"
          ? {
              mediaKind: PeerManager.videoKindForTransceiver(
                pc,
                event.transceiver,
                event.receiver,
                event.track
              ),
            }
          : undefined;
      this.#onTrack(
        roomId,
        remoteUserId,
        event.track,
        event.streams,
        event.receiver,
        options
      );
    };

    pc.onicecandidate = (event) => {
      if (event.candidate && event.candidate.candidate !== "") {
        const raw =
          typeof event.candidate.toJSON === "function"
            ? event.candidate.toJSON()
            : {
                candidate: event.candidate.candidate,
                sdpMid: event.candidate.sdpMid,
                sdpMLineIndex: event.candidate.sdpMLineIndex,
                usernameFragment: event.candidate.usernameFragment,
              };

        const candidatePayload = {};
        for (const field of [
          "candidate",
          "sdpMid",
          "sdpMLineIndex",
          "usernameFragment",
        ]) {
          if (raw[field] !== null && raw[field] !== undefined) {
            candidatePayload[field] = raw[field];
          }
        }

        this.#sendSignal(roomId, remoteUserId, {
          type: "candidate",
          candidate: candidatePayload,
        }).catch(() => {
          liveLog.warn("[live] failed to send candidate");
        });
      } else {
        this.#flushQueuedSignals(roomId, remoteUserId).catch(() => {
          liveLog.warn("[live] failed to flush signal queue");
        });
      }
    };

    pc.onicegatheringstatechange = () => {
      if (pc.iceGatheringState === "complete") {
        this.#flushQueuedSignals(roomId, remoteUserId).catch(() => {
          liveLog.warn("[live] failed to flush signal queue");
        });
      }
    };

    pc.onicecandidateerror = (event) => {
      // Usually one of several local addresses failing while another succeeds;
      // connection diagnostics tell the two apart, so this is not a warning.
      liveLog.info("[live] ICE candidate error for peer");
      if (!iceCandidateErrors.has(pc)) {
        iceCandidateErrors.set(pc, []);
      }
      recordIceError(iceCandidateErrors.get(pc), {
        url: event.url,
        errorCode: event.errorCode,
        errorText: event.errorText,
        address: event.address,
        port: event.port,
      });
    };

    pc.onconnectionstatechange = () => {
      liveLog.info(`[live] connectionState ${pc.connectionState} for peer`);
      if (pc.connectionState === "connected") {
        this.#clearOfferRetry(roomId, remoteUserId);
        this.#clearPeerRestart(roomId, remoteUserId);
        this.#clearConnectionTimeout(roomId, remoteUserId);
        this.#onPeerConnected(roomId, remoteUserId, pc);
        return;
      }

      if (pc.connectionState === "failed") {
        this.#clearOfferRetry(roomId, remoteUserId);
        this.#clearConnectionTimeout(roomId, remoteUserId);
        this.#schedulePeerRestart(roomId, remoteUserId, { immediate: true });
        return;
      }

      if (pc.connectionState === "disconnected") {
        this.#schedulePeerRestart(roomId, remoteUserId);
        return;
      }

      if (pc.connectionState === "closed") {
        this.destroy(roomId, remoteUserId, { closeConnection: false });
      }
    };

    pc.oniceconnectionstatechange = () => {
      liveLog.info(
        `[live] iceConnectionState ${pc.iceConnectionState} for peer`
      );
      if (
        pc.iceConnectionState === "connected" ||
        pc.iceConnectionState === "completed"
      ) {
        this.#clearPeerRestart(roomId, remoteUserId);
      } else if (pc.iceConnectionState === "failed") {
        this.#schedulePeerRestart(roomId, remoteUserId, { immediate: true });
      } else if (pc.iceConnectionState === "disconnected") {
        this.#schedulePeerRestart(roomId, remoteUserId);
      }
    };

    this.#startConnectionTimeout(roomId, remoteUserId, pc);

    return pc;
  }

  destroy(
    roomId,
    remoteUserId,
    {
      resetRestartAttempts = true,
      closeConnection = true,
      keepPendingCandidates = false,
      keepCandidatesForUfrag = null,
    } = {}
  ) {
    const peers = this.#peerConnections.get(roomId);
    const pc = peers?.get(remoteUserId);

    if (pc) {
      pc.ontrack = null;
      pc.onicecandidate = null;
      pc.onconnectionstatechange = null;
      pc.oniceconnectionstatechange = null;
      pc.onicegatheringstatechange = null;
      pc.onicecandidateerror = null;

      if (closeConnection) {
        try {
          pc.close();
        } catch {
          // ignore close errors
        }
      }

      peers.delete(remoteUserId);
    }

    this.#clearOfferRetry(roomId, remoteUserId);
    if (resetRestartAttempts) {
      this.#clearPeerRestart(roomId, remoteUserId);
    } else {
      this.#clearPeerRestartTimer(roomId, remoteUserId);
    }
    this.#clearConnectionTimeout(roomId, remoteUserId);
    if (!keepPendingCandidates) {
      if (keepCandidatesForUfrag) {
        const key = PeerManager.peerKey(roomId, remoteUserId);
        const filtered = (this.#pendingCandidates.get(key) || []).filter(
          (candidate) => candidate?.usernameFragment === keepCandidatesForUfrag
        );
        if (filtered.length > 0) {
          this.#pendingCandidates.set(key, filtered);
        } else {
          this.#pendingCandidates.delete(key);
        }
      } else {
        this.#clearPendingCandidates(roomId, remoteUserId);
      }
    }
    this.#clearSignalQueue(roomId, remoteUserId);
    this.#onPeerDestroyed(roomId, remoteUserId);
  }

  destroyRoom(roomId) {
    const peers = this.#peerConnections.get(roomId);
    if (peers) {
      Array.from(peers.keys()).forEach((remoteUserId) => {
        this.destroy(roomId, remoteUserId);
      });
      this.#peerConnections.delete(roomId);
    }
  }

  async initiateOffer(roomId, remoteUserId) {
    const peers = this.#peerConnections.get(roomId);
    const pc = peers?.get(remoteUserId);

    if (!pc) {
      return;
    }

    if (pc.signalingState !== "stable") {
      // An inbound offer/answer is already mid-flight on this peer; the
      // inbound handler will drive negotiation. The connection timeout in
      // #startConnectionTimeout is the safety net if it stalls.

      liveLog.info(
        `[live] skipping offer for peer: signalingState=${pc.signalingState}`
      );
      return;
    }

    try {
      const offer = await pc.createOffer();
      await pc.setLocalDescription(offer);
      this.#sendSignal(roomId, remoteUserId, offer).catch(() => {
        liveLog.warn("[live] failed to send offer");
      });
    } catch {
      liveLog.warn("[live] failed to create offer");
    }
  }

  scheduleOfferRetry(roomId, remoteUserId, delay = null) {
    const key = PeerManager.peerKey(roomId, remoteUserId);

    if (this.#destroyed || this.#offerRetryTimers.has(key)) {
      return;
    }

    delay ??= timing.offerRetryBaseDelayMs;

    const attempts = this.#offerRetryAttempts.get(key) || 0;

    if (attempts >= PeerManager.#maxOfferRetries) {
      liveLog.warn(
        `[live] max offer retries (${PeerManager.#maxOfferRetries}) reached for peer`
      );
      return;
    }

    const actualDelay = Math.min(
      delay * Math.pow(2, attempts),
      timing.maxOfferRetryDelayMs
    );

    liveLog.info(
      `[live] scheduling offer retry for peer (attempt ${attempts + 1}/${PeerManager.#maxOfferRetries}, delay ${actualDelay}ms)`
    );

    const timer = setTimeout(async () => {
      this.#offerRetryTimers.delete(key);
      this.#offerRetryAttempts.set(key, attempts + 1);
      await this.initiateOffer(roomId, remoteUserId);
    }, actualDelay);

    this.#offerRetryTimers.set(key, timer);
  }

  clearOfferRetry(roomId, remoteUserId) {
    this.#clearOfferRetry(roomId, remoteUserId);
  }

  clearPeerRestart(roomId, remoteUserId) {
    this.#clearPeerRestart(roomId, remoteUserId);
  }

  scheduleRestart(roomId, remoteUserId, options = {}) {
    this.#schedulePeerRestart(roomId, remoteUserId, options);
  }

  queuePendingCandidate(roomId, remoteUserId, candidate) {
    const key = PeerManager.peerKey(roomId, remoteUserId);
    const queue = this.#pendingCandidates.get(key) || [];
    queue.push(candidate);
    this.#pendingCandidates.set(key, queue);

    liveLog.info(
      `[live] queued ICE candidate for peer (${queue.length} pending)`
    );
  }

  async flushPendingCandidates(roomId, remoteUserId, pc) {
    const key = PeerManager.peerKey(roomId, remoteUserId);
    const candidates = this.#pendingCandidates.get(key);

    if (!candidates?.length) {
      return;
    }

    this.#pendingCandidates.delete(key);

    liveLog.info(
      `[live] flushing ${candidates.length} queued ICE candidates for peer`
    );

    for (const candidate of candidates) {
      try {
        await pc.addIceCandidate(new RTCIceCandidate(candidate));
      } catch {
        liveLog.warn("[live] failed to add queued ICE candidate for peer");
      }
    }
  }

  async restart(roomId, remoteUserId) {
    if (this.#destroyed) {
      return;
    }

    if (!this.#shouldRestartPeer(roomId, remoteUserId)) {
      this.#clearPeerRestart(roomId, remoteUserId);
      return;
    }

    this.destroy(roomId, remoteUserId, { resetRestartAttempts: false });

    await this.create(roomId, remoteUserId);

    if (!this.#shouldRestartPeer(roomId, remoteUserId)) {
      this.destroy(roomId, remoteUserId);
      return;
    }

    await this.initiateOffer(roomId, remoteUserId);
  }

  // Terminal: the manager schedules no further timers and creates no further
  // connections afterwards, so in-flight async (a restart mid-await, a late
  // retry) lands on a no-op instead of resurrecting state.
  destroyAll() {
    this.#destroyed = true;

    for (const [roomId, peers] of this.#peerConnections) {
      for (const remoteUserId of Array.from(peers.keys())) {
        this.destroy(roomId, remoteUserId);
      }
    }
    this.#peerConnections.clear();

    this.#peerReconnectTimers.forEach((timer) => clearTimeout(timer));
    this.#peerReconnectTimers.clear();
    this.#offerRetryTimers.forEach((timer) => clearTimeout(timer));
    this.#offerRetryTimers.clear();
    this.#offerRetryAttempts.clear();
    this.#restartAttempts.clear();
    this.#connectionTimeouts.forEach((timer) => clearTimeout(timer));
    this.#connectionTimeouts.clear();
    this.#pendingCandidates.clear();
  }

  // --- private ---

  #startConnectionTimeout(roomId, remoteUserId, pc) {
    const key = PeerManager.peerKey(roomId, remoteUserId);

    if (this.#destroyed || this.#connectionTimeouts.has(key)) {
      return;
    }

    const isCurrentPeer = () =>
      !this.#destroyed &&
      this.#peerConnections.get(roomId)?.get(remoteUserId) === pc;

    const timer = setTimeout(() => {
      this.#connectionTimeouts.delete(key);

      if (!isCurrentPeer()) {
        return;
      }

      if (pc.connectionState === "new") {
        liveLog.warn(
          `[live] connection stuck in "new" (${timing.connectionTimeoutMs}ms) for peer; restarting`
        );
        this.#schedulePeerRestart(roomId, remoteUserId, { immediate: true });
      } else if (pc.connectionState === "connecting") {
        // Relay-to-relay checks can outlast connectionTimeoutMs, so allow up
        // to connectingTimeoutMs before restarting a wedged "connecting" peer.
        const remainingMs = Math.max(
          0,
          timing.connectingTimeoutMs - timing.connectionTimeoutMs
        );
        const connectingTimer = setTimeout(() => {
          this.#connectionTimeouts.delete(key);

          if (!isCurrentPeer()) {
            return;
          }

          if (
            pc.connectionState !== "connected" &&
            pc.connectionState !== "closed"
          ) {
            liveLog.warn(
              `[live] connection stuck in "${pc.connectionState}" (${timing.connectingTimeoutMs}ms) for peer; restarting`
            );
            this.#schedulePeerRestart(roomId, remoteUserId, {
              immediate: true,
            });
          }
        }, remainingMs);

        this.#connectionTimeouts.set(key, connectingTimer);
      }
    }, timing.connectionTimeoutMs);

    this.#connectionTimeouts.set(key, timer);
  }

  #clearConnectionTimeout(roomId, remoteUserId) {
    const key = PeerManager.peerKey(roomId, remoteUserId);
    const timer = this.#connectionTimeouts.get(key);

    if (timer) {
      clearTimeout(timer);
      this.#connectionTimeouts.delete(key);
    }
  }

  #clearOfferRetry(roomId, remoteUserId) {
    const key = PeerManager.peerKey(roomId, remoteUserId);
    const timer = this.#offerRetryTimers.get(key);

    if (timer) {
      clearTimeout(timer);
      this.#offerRetryTimers.delete(key);
    }

    this.#offerRetryAttempts.delete(key);
  }

  #schedulePeerRestart(roomId, remoteUserId, options = {}) {
    const key = PeerManager.peerKey(roomId, remoteUserId);

    if (this.#destroyed || this.#peerReconnectTimers.has(key)) {
      return;
    }

    const attempts = this.#restartAttempts.get(key) || 0;

    if (attempts >= PeerManager.#maxRestartAttempts) {
      liveLog.warn(
        `[live] max restart attempts (${PeerManager.#maxRestartAttempts}) reached for peer`
      );
      return;
    }

    const baseDelay = options.immediate
      ? timing.restartImmediateDelayMs
      : timing.restartDisconnectedDelayMs;
    const delay = Math.min(
      baseDelay * Math.pow(2, attempts),
      timing.maxRestartDelayMs
    );

    liveLog.info(
      `[live] scheduling peer restart for peer (attempt ${attempts + 1}/${PeerManager.#maxRestartAttempts}, delay ${delay}ms)`
    );

    const timer = setTimeout(() => {
      this.#peerReconnectTimers.delete(key);
      this.#restartAttempts.set(key, attempts + 1);
      this.restart(roomId, remoteUserId).catch(() => {
        liveLog.warn("[live] failed to restart peer connection");
      });
    }, delay);

    this.#peerReconnectTimers.set(key, timer);
  }

  #clearPeerRestart(roomId, remoteUserId) {
    this.#clearPeerRestartTimer(roomId, remoteUserId);
    this.#restartAttempts.delete(PeerManager.peerKey(roomId, remoteUserId));
  }

  #clearPeerRestartTimer(roomId, remoteUserId) {
    const key = PeerManager.peerKey(roomId, remoteUserId);
    const timer = this.#peerReconnectTimers.get(key);

    if (timer) {
      clearTimeout(timer);
      this.#peerReconnectTimers.delete(key);
    }
  }

  #clearPendingCandidates(roomId, remoteUserId) {
    const key = PeerManager.peerKey(roomId, remoteUserId);
    this.#pendingCandidates.delete(key);
  }
}
