import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { getOwner } from "@ember/owner";
import { cancel, next } from "@ember/runloop";
import Service, { service } from "@ember/service";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import { manuallyTrack } from "discourse/lib/tracked-tools";
import { authorizesOneOrMoreExtensions } from "discourse/lib/uploads";
import Draft from "discourse/models/draft";
import { i18n } from "discourse-i18n";
import liveLog from "discourse/plugins/live/discourse/lib/live/logger";
import { confirmMeshPrivacy } from "../../components/modal/live-mesh-privacy-warning.gjs";
import {
  reportJoinedWithoutMic,
  reportMicAcquisitionFailure,
} from "../../components/modal/live-mic-permission.gjs";
import AudioMonitor from "../../lib/live/audio-monitor.js";
import { RING_SECONDS } from "../../lib/live/call-constants.js";
import {
  collectLocalInfo,
  collectPeers,
  probeIceServers,
} from "../../lib/live/connection-diagnostics.js";
import {
  fileTransferMaxSize,
  isAuthorizedFileName,
} from "../../lib/live/file-transfer-limits.js";
import FileTransferManager from "../../lib/live/file-transfer-manager.js";
import HeartbeatManager from "../../lib/live/heartbeat-manager.js";
import IdleTracker, { idleThresholds } from "../../lib/live/idle-tracker.js";
import { consumePendingInviteRef } from "../../lib/live/invite-ref.js";
import LivekitCoordinator from "../../lib/live/livekit-coordinator.js";
import LocalAudioPipeline from "../../lib/live/local-audio-pipeline.js";
import LocalRecordingCoordinator from "../../lib/live/local-recording-coordinator.js";
import LocalVideoManager from "../../lib/live/local-video-manager.js";
import {
  applyOutputDevice,
  preferredOutputDeviceId,
  setPreferredOutputDeviceId,
} from "../../lib/live/media-devices.js";
import MeshSignalHandler from "../../lib/live/mesh-signal-handler.js";
import ParticipantAudio from "../../lib/live/participant-audio.js";
import PeerManager from "../../lib/live/peer-manager.js";
import PresencePendingPeers from "../../lib/live/presence-pending-peers.js";
import PttManager from "../../lib/live/ptt-manager.js";
import {
  allowedQualityTiers,
  clampQuality,
  preferredCameraQuality,
  preferredScreenContent,
  preferredScreenQuality,
  preferredVoiceQuality,
  QUALITY_STANDARD,
  setPreferredCameraQuality,
  setPreferredScreenContent,
  setPreferredScreenQuality,
  setPreferredVoiceQuality,
} from "../../lib/live/quality-preferences.js";
import RemoteStreamRegistry from "../../lib/live/remote-stream-registry.js";
import { activeRingingEntries } from "../../lib/live/ringing.js";
import RoomMessageQueue from "../../lib/live/room-message-queue.js";
import RosterHandler from "../../lib/live/roster-handler.js";
import { iceUfrag } from "../../lib/live/sdp-utils.js";
import SignalingManager from "../../lib/live/signaling.js";
import {
  playConnectedSound,
  playDeafenSound,
  playDisconnectedSound,
  playMuteSound,
  playUndeafenSound,
  playUnmuteSound,
  schedulePlaybackResume,
  startWaitingSound,
  stopCallSounds,
  unlockAudio,
} from "../../lib/live/sound-effects.js";
import {
  participantCanSpeak,
  remoteTrackAllowed,
} from "../../lib/live/stage-roles.js";
import TranscriptionCoordinator from "../../lib/live/transcription-coordinator.js";
import { applyVoiceQuality } from "../../lib/live/video-quality.js";

// Pre-rename key, kept so saved preferences survive.
const CAMERA_ENABLED_KEY_PREFIX = "voice-camera-enabled";
const KEEP_CAMERA_WHILE_SCREEN_SHARING_KEY =
  "live_keep_camera_while_screen_sharing";

function offerSenderIds(signalPayloads) {
  return new Set(
    signalPayloads
      .filter((payload) =>
        (payload.events ?? [payload.data]).some(
          (event) => event?.type === "offer"
        )
      )
      .map((payload) => Number(payload.sender_id))
  );
}

// Multiple offers from the same sender queued while mic acquisition blocked join
// mean the earlier offer(s) are dead (e.g. initial offer + ICE restart); only
// the final offer and candidates belonging to its ufrag should be replayed.
function coalesceQueuedSignals(signalPayloads) {
  if (!signalPayloads.length) {
    return signalPayloads;
  }

  const entriesBySender = new Map();

  signalPayloads.forEach((payload, payloadIndex) => {
    const senderId = Number(payload.sender_id);
    if (!Number.isFinite(senderId) || senderId <= 0) {
      return;
    }

    const events = Array.isArray(payload.events)
      ? payload.events
      : payload.data
        ? [payload.data]
        : [];
    let list = entriesBySender.get(senderId);
    if (!list) {
      list = [];
      entriesBySender.set(senderId, list);
    }

    events.forEach((event, eventIndex) => {
      list.push({ payloadIndex, eventIndex, event });
    });
  });

  const droppedByPayload = new Map();

  for (const entries of entriesBySender.values()) {
    const offerIndices = [];
    for (let i = 0; i < entries.length; i++) {
      if (entries[i].event?.type === "offer") {
        offerIndices.push(i);
      }
    }

    if (offerIndices.length <= 1) {
      continue;
    }

    const lastOfferIdx = offerIndices.at(-1);
    const lastUfrag = iceUfrag(entries[lastOfferIdx].event.sdp);

    for (let i = 0; i < lastOfferIdx; i++) {
      const { payloadIndex, eventIndex, event } = entries[i];
      const keep =
        event?.type !== "offer" &&
        (event?.type !== "candidate" ||
          Boolean(
            lastUfrag && event.candidate?.usernameFragment === lastUfrag
          ));

      if (!keep) {
        let dropped = droppedByPayload.get(payloadIndex);
        if (!dropped) {
          dropped = new Set();
          droppedByPayload.set(payloadIndex, dropped);
        }
        dropped.add(eventIndex);
      }
    }
  }

  if (droppedByPayload.size === 0) {
    return signalPayloads;
  }

  const result = [];
  signalPayloads.forEach((payload, payloadIndex) => {
    const dropped = droppedByPayload.get(payloadIndex);
    if (!dropped) {
      result.push(payload);
      return;
    }

    const events = Array.isArray(payload.events)
      ? payload.events
      : payload.data
        ? [payload.data]
        : [];
    const remaining = events.filter((_, idx) => !dropped.has(idx));
    if (remaining.length === 0) {
      return;
    }

    const copy = { ...payload, events: remaining };
    delete copy.data;
    result.push(copy);
  });

  return result;
}

export default class LiveWebrtcService extends Service {
  @service currentUser;
  @service keyValueStore;
  @service messageBus;
  @service modal;
  @service router;
  @service siteSettings;
  @service site;
  @service("live-reactions") liveReactions;
  @service("live-rooms") liveRooms;
  @service toasts;

  @tracked activeRoomId = null;
  @tracked watchingRoomId = null;
  @tracked audioEnabled = true;
  @tracked deafened = false;
  @tracked remoteStreamsRevision = 0;
  @tracked connectionRevision = 0;
  @tracked idleState = "active";
  @tracked pttEnabled = false;
  @tracked pttKey = "Space";
  @tracked pttActive = false;
  @tracked autoStatusEnabled = true;
  @tracked callWidgetHidden = false;
  @tracked outputDeviceId;
  @tracked voiceQuality = preferredVoiceQuality();
  @tracked cameraQuality = preferredCameraQuality();
  @tracked screenQuality = preferredScreenQuality();
  @tracked screenContent = preferredScreenContent();
  @tracked cameraPermissionGranted = false;
  @tracked keepCameraWhileScreenSharing = true;
  @tracked obsIngress = null;
  @tracked localObsVideoStream = null;

  #connectingRoomIds = new Set();
  #activeRoomIds = new Set();
  #joinRevision = 0;
  #connectingParticipantSnapshots = new Map();
  #connectingSignalQueue = new Map();
  // Server-attested participant session per room, from the join response
  // (rotated by livekit_token). Signal/heartbeat/state requests must carry it:
  // the server binds signaling authority to this session instead of to roster
  // presence, which propagates asynchronously.
  #roomSessions = new Map();
  // Per-room transport tag ("mesh" | "livekit"), read from the join response.
  // Rooms without a tag (older servers, messages arriving before the join
  // response, tests) default to mesh, so every guard below is a tautology on
  // pure-P2P installs.
  #roomTransports = new Map();
  // ICE configuration from the most recent join response. Server-provided so
  // TURN credentials can be minted per user and per session instead of being
  // exposed as client site settings. Peers are only created for active rooms,
  // and a room only becomes active after its join response arrives, so this
  // is always populated before it is read.
  #iceConfig = null;
  #acquiringDeferredMicrophone = false;
  #roomHandlerCallbacks = new Map();
  #deferredTeardownTimers = new Map();
  #pendingPlaybackElements = new WeakSet();
  #boundAudioTrackIds = new WeakMap();
  #boundVideoTrackIds = new WeakMap();
  #cameraRestorePromise = null;
  #queuedCameraRestoreRoomId = null;
  #cameraPermissionStatus = null;
  #cameraPermissionChangeHandler = null;
  #cameraPermissionSyncPromise = null;
  #localObsVideoRoomId = null;

  #signaling;
  #peerManager;
  #fileTransfers;
  #meshSignals;
  #audioMonitor;
  #idleTracker;
  #localAudio;
  #localVideo;
  #pttManager;
  #roomMessageQueue;
  #remoteStreamRegistry;
  #participantAudio;
  #heartbeat;
  #presencePending;
  #livekit;
  #roster;
  #transcription;
  #localRecording;

  #videoWatchers = new Map();
  #watchUpdates = new Map();
  #roomTypes = new Map();

  constructor() {
    super(...arguments);

    this.#pttManager = new PttManager({
      onPress: () => this.#handlePttPress(),
      onReleaseImmediate: () => this.#handlePttRelease(),
      onReleaseDebounced: () => this.#broadcastMuteState(),
      isConnected: () => this.#activeRoomIds.size > 0,
    });

    this.pttEnabled = this.#pttManager.enabled;
    this.pttKey = this.#pttManager.key;

    this.#signaling = new SignalingManager({
      isActiveRoom: (id) => this.#activeRoomIds.has(id),
      hasPeer: (roomId, uid) => this.#peerManager.has(roomId, uid),
      getParticipantSessionId: (roomId) => this.#roomSessions.get(roomId),
    });

    this.#fileTransfers = new FileTransferManager({
      getMaxFileSize: () => this.maxFileTransferSize,
      isEligible: (roomId, userId) =>
        this.#fileTransferEligible(roomId, userId),
      isSendAllowed: (roomId, userId) =>
        this.#canInitiateFileTransfer(roomId, userId),
      isReceiveAllowed: (roomId, userId) => this.canReceiveFile(roomId, userId),
      isFileTypeAllowed: (name, { roomId, userId, direction }) =>
        direction === "outgoing"
          ? this.canSendFileType(name)
          : isAuthorizedFileName(
              name,
              this.#participant(roomId, userId)?.can_send_staff_file_types ===
                true,
              this.siteSettings
            ),
    });

    this.#peerManager = new PeerManager({
      onFileChannel: (roomId, userId, channel, getMaxMessageSize) =>
        this.#fileTransfers.attach(roomId, userId, channel, getMaxMessageSize),
      getIceServers: () => this.iceServers,
      getIceTransportPolicy: () => this.iceTransportPolicy,
      getLocalStream: () => this.localStream,
      getLocalVideoTrack: (roomId, uid) =>
        this.#localVideo.cameraTrackFor(roomId, uid),
      getLocalScreenVideoTrack: (roomId, uid) =>
        this.#localVideo.screenTrackFor(roomId, uid),
      getLocalScreenAudioTrack: (roomId, uid) =>
        this.#localVideo.screenAudioTrackFor(roomId, uid),
      sendSignal: (roomId, uid, payload) =>
        this.#signaling.send(roomId, uid, payload),
      flushQueuedSignals: (roomId, uid) =>
        this.#signaling.flushQueued(roomId, uid),
      canPublishMedia: (roomId) => this.#canPublishMediaIn(roomId),
      onTrack: (roomId, uid, track, streams, receiver, options) =>
        this.#registerRemoteTrack(
          roomId,
          uid,
          track,
          streams,
          receiver,
          options
        ),
      clearSignalQueue: (roomId, uid) =>
        this.#signaling.clearForPeer(roomId, uid),
      onPeerDestroyed: (roomId, uid) => {
        this.#fileTransfers.disconnect(roomId, uid);
        this.#removeRemoteStream(roomId, uid);
      },
      onPeerConnected: (roomId, uid, pc) => {
        const tier = this.effectiveVoiceQuality(roomId);
        if (tier !== QUALITY_STANDARD) {
          const sender = PeerManager.micSenderFor(pc);
          if (sender?.track) {
            applyVoiceQuality([sender], tier);
          }
        }
      },
      shouldRestartPeer: (roomId, uid) =>
        this.#meshSignals.shouldMaintainPeerConnection(roomId, uid),
    });

    this.#audioMonitor = new AudioMonitor({
      onSpeakingChange: (roomId, userId, speaking) =>
        this.liveRooms?.setParticipantSpeaking(roomId, userId, speaking),
      onVoiceActivity: () => this.#idleTracker?.onVoiceActivity(),
    });

    this.#idleTracker = new IdleTracker({
      onIdleStateChange: (state, wasAfk) =>
        this.#handleIdleStateChange(state, wasAfk),
      onAutoMute: () => this.#handleAutoMute(),
      onDisconnect: () => this.#handleIdleDisconnect(),
      getThresholds: () => idleThresholds(this.siteSettings),
    });

    this.#localAudio = new LocalAudioPipeline({
      onStreamChanged: () => this.#syncLocalStreamState(),
      onSuppressionFailed: () => {
        this.toasts.error({
          duration: "long",
          data: {
            message: i18n("live.voice_settings.noise_suppression_failed"),
          },
        });
      },
      replaceTrackOnPeers: () => this.#replaceTrackOnAllPeers(),
    });

    this.outputDeviceId = preferredOutputDeviceId();

    this.#roomMessageQueue = new RoomMessageQueue();

    this.#remoteStreamRegistry = new RemoteStreamRegistry({
      onChange: () => {
        this.remoteStreamsRevision++;
        this.#localRecording.sync();
      },
      onMicTrack: (roomId, userId, stream, receiver) => {
        this.#audioMonitor.ensure(roomId, userId, stream, false, { receiver });
        this.#transcription.attachRemote(roomId, userId, stream);
      },
    });

    this.#transcription = new TranscriptionCoordinator({
      siteSettings: this.siteSettings,
      getParticipantSessionId: (roomId) => this.#roomSessions.get(roomId),
      getCurrentUserId: () => this.currentUser?.id,
      getRoom: (roomId) => this.liveRooms?.roomById(roomId),
      isActiveRoom: (roomId) => this.#activeRoomIds.has(roomId),
      getActiveRoomIds: () => this.#activeRoomIds,
      getRemoteUserIds: (roomId) =>
        this.#remoteStreamRegistry.userIdsFor(roomId),
      getRemoteStream: (roomId, userId) =>
        this.#remoteStreamRegistry.streamFor(roomId, userId),
      getLocalStream: () => this.localStream,
      setParticipantTranscribing: (roomId, transcribing) =>
        this.liveRooms?.setParticipantVideoState(roomId, this.currentUser?.id, {
          is_transcribing: transcribing,
        }),
      saveDraft: (key, sequence, data) =>
        Draft.save(key, sequence, data, this.messageBus.clientId),
      openComposer: (opts) =>
        getOwner(this).lookup("service:composer").open(opts),
      showError: (messageKey) =>
        this.toasts.error({
          duration: "long",
          data: { message: i18n(messageKey) },
        }),
    });

    this.#localRecording = new LocalRecordingCoordinator({
      getCurrentUserId: () => this.currentUser?.id,
      getParticipantSessionId: (roomId) => this.#roomSessions.get(roomId),
      getRoom: (roomId) => this.liveRooms?.roomById(roomId),
      isActiveRoom: (roomId) => this.isActiveRoom(roomId),
      getAudioTracks: (roomId) => this.#localRecordingAudioTracks(roomId),
      setParticipantRecording: (roomId, recording) =>
        this.liveRooms?.setParticipantVideoState(roomId, this.currentUser?.id, {
          is_recording_locally: recording,
        }),
      showNotice: (messageKey) =>
        this.toasts.success({
          duration: "long",
          data: { message: i18n(messageKey) },
        }),
      showError: (messageKey) =>
        this.toasts.error({
          duration: "extra-long",
          data: { message: i18n(messageKey) },
        }),
    });

    this.#participantAudio = new ParticipantAudio({
      isDeafened: () => this.deafened,
    });

    this.#heartbeat = new HeartbeatManager({
      isActiveRoom: (roomId) => this.#activeRoomIds.has(roomId),
      buildPayload: (roomId) => this.#heartbeatPayload(roomId),
      onExpelled: (roomId) => this.leave({ id: roomId }),
    });

    this.#presencePending = new PresencePendingPeers({
      // Pending peers came from an early offer, which a reconnecting member's
      // listing doesn't confirm.
      onExpired: (roomId, userId) => {
        if (
          !this.#meshSignals.shouldMaintainPeerConnection(roomId, userId, {
            allowReconnecting: false,
          })
        ) {
          this.#peerManager.destroy(roomId, userId);
        }
      },
    });

    this.#localVideo = new LocalVideoManager({
      peerManager: this.#peerManager,
      getParticipantSessionId: (roomId) => this.#roomSessions.get(roomId),
      getLivekitSession: (roomId) => this.#livekit.sessionFor(roomId),
      isMeshRoom: (roomId) => this.#isMeshRoom(roomId),
      isActiveRoom: (roomId) => this.#activeRoomIds.has(roomId),
      isConnectingRoom: (roomId) => this.#connectingRoomIds.has(roomId),
      getFirstActiveRoomId: () => this.#firstActiveRoomId(),
      getActiveRoomId: () => this.activeRoomId,
      getRoom: (roomId) => this.liveRooms?.roomById(roomId),
      canPublish: (kind, roomId) => this.canPublish(kind, roomId),
      getCameraQuality: (roomId) => this.effectiveCameraQuality(roomId),
      getScreenQuality: (roomId) => this.effectiveScreenQuality(roomId),
      getScreenContent: () => this.screenContent,
      shouldKeepCameraWhileScreenSharing: () =>
        this.keepCameraWhileScreenSharing,
      isBlurAllowed: () => this.videoBlurAvailable,
      setParticipantVideoState: (roomId, state) =>
        this.liveRooms?.setParticipantVideoState(
          roomId,
          this.currentUser?.id,
          state
        ),
      onScreenShareEnded: () => {
        this.#localRecording.sync();
        if (this.watchingRoomId) {
          this.#restorePreferredCamera(this.watchingRoomId);
        }
      },
      showError: (messageKey) =>
        this.toasts.error({
          duration: "long",
          data: { message: i18n(messageKey) },
        }),
    });

    this.#meshSignals = new MeshSignalHandler({
      peerManager: this.#peerManager,
      signaling: this.#signaling,
      presencePending: this.#presencePending,
      getCurrentUserId: () => this.currentUser?.id,
      isActiveRoom: (roomId) => this.#activeRoomIds.has(roomId),
      getRoom: (roomId) => this.liveRooms?.roomById(roomId),
      isRoleChangeInProgress: (roomId) =>
        this.#roster.isRoleChangeInProgress(roomId),
      addProvisionalParticipant: (roomId, participant) =>
        this.liveRooms?.addParticipant(roomId, participant),
      onOfferHandled: async (roomId) => {
        if (this.hasLocalVideo) {
          await this.#localVideo.syncSenders(roomId);
        }
      },
    });

    this.#livekit = new LivekitCoordinator({
      getCurrentUserId: () => this.currentUser?.id,
      getParticipantSessionId: (roomId) => this.#roomSessions.get(roomId),
      onParticipantSessionRenewed: (roomId, sessionId) => {
        if (sessionId) {
          this.#roomSessions.set(roomId, sessionId);
        }
      },
      getLocalStream: () => this.localStream,
      getLocalCameraTrack: () => this.localCameraTrack,
      getLocalScreenTrack: () => this.localScreenTrack,
      getLocalScreenAudioTrack: () => this.localScreenAudioTrack,
      getVideoPublisherCount: (roomId) => this.videoPublisherCount(roomId),
      getQualityTiers: (roomId) => ({
        live: this.effectiveVoiceQuality(roomId),
        camera: this.effectiveCameraQuality(roomId),
        screen: this.effectiveScreenQuality(roomId),
      }),
      onTrack: (roomId, userId, track, streams, receiver, options) => {
        const room = this.liveRooms.roomById(roomId);
        if (userId < 0 && (!room || !participantCanSpeak(room, userId))) {
          return;
        }
        this.#remoteStreamRegistry.register(
          roomId,
          userId,
          track,
          streams,
          receiver,
          options
        );
      },
      removeRemoteStream: (roomId, userId) =>
        this.#removeRemoteStream(roomId, userId),
      onParticipantMediaGone: (roomId, userId, options) =>
        this.#remoteStreamRegistry.removeMedia(roomId, userId, options),
      onLocalObsVideoTrack: (roomId, track) =>
        this.#setLocalObsVideoTrack(roomId, track),
      onSelfObsStateChange: (roomId, connected) =>
        this.#handleSelfObsStateChange(roomId, connected),
      getRemoteUserIds: (roomId) =>
        this.#remoteStreamRegistry.userIdsFor(roomId),
      bumpConnectionRevision: () => this.#bumpConnectionRevision(),
      isActiveRoom: (roomId) => this.#activeRoomIds.has(roomId),
      isConnectingRoom: (roomId) => this.#connectingRoomIds.has(roomId),
      isJoinCurrent: (revision) => this.#joinRevision === revision,
      leave: (roomId, options) => this.leave({ id: roomId }, options),
      unwindFailedJoin: (roomId) => {
        this.#handleJoinFailure(roomId);
        // The failure landed after the active-mark, which #handleJoinFailure
        // (built for pre-mark failures) doesn't unwind.
        this.#clearActiveRoomId(roomId);
      },
      showError: (messageKey) =>
        this.toasts.error({
          duration: "extra-long",
          data: { message: i18n(messageKey) },
        }),
      showNotice: (messageKey) =>
        this.toasts.default({
          duration: "extra-long",
          data: { message: i18n(messageKey) },
        }),
    });

    this.#roster = new RosterHandler({
      peerManager: this.#peerManager,
      signaling: this.#signaling,
      presencePending: this.#presencePending,
      livekit: this.#livekit,
      toasts: this.toasts,
      getCurrentUserId: () => this.currentUser?.id,
      getChatSound: () => this.currentUser?.chat_sound,
      getRoom: (roomId) => this.liveRooms?.roomById(roomId),
      isActiveRoom: (roomId) => this.#activeRoomIds.has(roomId),
      isConnectingRoom: (roomId) => this.#connectingRoomIds.has(roomId),
      isShowingRoomPage: (roomId) => this.#isShowingRoomPage(roomId),
      isMeshRoom: (roomId) => this.#isMeshRoom(roomId),
      registerTrack: (roomId, userId, track, streams, receiver, options) =>
        this.#registerRemoteTrack(
          roomId,
          userId,
          track,
          streams,
          receiver,
          options
        ),
      getRemoteUserIds: (roomId) =>
        this.#remoteStreamRegistry.userIdsFor(roomId),
      removeRemoteStream: (roomId, userId) =>
        this.#removeRemoteStream(roomId, userId),
      removeRemoteMedia: (roomId, userId, options) =>
        this.#remoteStreamRegistry.removeMedia(roomId, userId, options),
      removeAllRemoteStreams: (roomId) => this.#removeAllRemoteStreams(roomId),
      getLocalVideoKind: () => this.localVideoKind,
      syncVideoSenders: (roomId) => this.#localVideo.syncSenders(roomId),
      stopLocalVideo: () => this.#localVideo.stop(),
      getLocalStream: () => this.localStream,
      acquireMicrophone: () => this.#acquireMicrophoneWithFeedback(),
      setMicEnabled: (enabled) => this.#setMicEnabled(enabled),
      getPttEnabled: () => this.pttEnabled,
      stopLocalAudio: () => this.#localAudio.stop(),
      ensureLocalAudioMonitor: (roomId) =>
        this.#audioMonitor.ensure(
          roomId,
          this.currentUser?.id,
          this.localStream,
          true
        ),
      acceptSpeakInvitation: (roomId) => this.acceptSpeakInvitation(roomId),
      declineSpeakInvitation: (roomId) => this.declineSpeakInvitation(roomId),
    });

    try {
      const stored = localStorage.getItem("voice_auto_status_enabled");
      this.autoStatusEnabled = stored !== "false";
    } catch {
      this.autoStatusEnabled = true;
    }

    try {
      this.callWidgetHidden =
        localStorage.getItem("voice_call_widget_hidden") === "true";
    } catch {
      this.callWidgetHidden = false;
    }

    try {
      const stored = localStorage.getItem(KEEP_CAMERA_WHILE_SCREEN_SHARING_KEY);
      this.keepCameraWhileScreenSharing = stored !== "false";
    } catch {
      this.keepCameraWhileScreenSharing = true;
    }
  }

  willDestroy() {
    super.willDestroy(...arguments);

    this.#joinRevision++;
    this.#pttManager.destroy();
    this.#idleTracker.stop();
    this.#audioMonitor.destroyAll();
    this.#fileTransfers.destroy();
    this.#peerManager.destroyAll();
    this.#livekit.destroy();
    this.#signaling.destroy();

    this.#watchUpdates.forEach((timer) => cancel(timer));
    this.#watchUpdates.clear();
    this.#videoWatchers.clear();
    this.watchingRoomId = null;
    this.#cameraRestorePromise = null;
    this.#queuedCameraRestoreRoomId = null;
    this.#detachCameraPermissionStatus();
    this.#localVideo.destroy();
    this.#localAudio.stop();
    this.#transcription.destroy();
    this.#localRecording.destroy();

    this.#roomHandlerCallbacks.forEach((callback, roomId) => {
      this.liveRooms?.unregisterRoomHandler(roomId, callback);
    });
    this.#roomHandlerCallbacks.clear();
    this.#heartbeat.stopAll();
    this.#deferredTeardownTimers.forEach((_, timer) => clearTimeout(timer));
    this.#deferredTeardownTimers.clear();
    this.#connectingRoomIds.clear();
    this.#connectingParticipantSnapshots.clear();
    this.#connectingSignalQueue.clear();
    this.#roomTransports.clear();
    this.#roomSessions.clear();
    this.#presencePending.clearAll();
    this.#roomMessageQueue.clearAll();
  }

  get iceServers() {
    return this.#iceConfig?.servers ?? [];
  }

  get iceTransportPolicy() {
    return this.#iceConfig?.transport_policy ?? "all";
  }

  // --- Local audio pipeline delegates ---

  get localStream() {
    return this.#localAudio.stream;
  }

  get noiseSuppressionEnabled() {
    return this.#localAudio.noiseSuppressionEnabled;
  }

  get noiseSuppressionState() {
    return this.#localAudio.noiseSuppressionState;
  }

  get noiseSuppressionMode() {
    return this.#localAudio.noiseSuppressionMode;
  }

  get echoCancellation() {
    return this.#localAudio.echoCancellation;
  }

  get autoGainControl() {
    return this.#localAudio.autoGainControl;
  }

  get gateThreshold() {
    return this.#localAudio.gateThreshold;
  }

  get inputDeviceId() {
    return this.#localAudio.inputDeviceId;
  }

  // --- Subtitles & transcript delegates ---

  get subtitlesAvailable() {
    return this.#transcription.available;
  }

  get subtitlesEnabled() {
    return this.#transcription.enabled;
  }

  get subtitlesLoading() {
    return this.#transcription.loading;
  }

  get subtitlesProgress() {
    return this.#transcription.progress;
  }

  get sttModel() {
    return this.#transcription.sttModel;
  }

  get captions() {
    return this.#transcription.captions;
  }

  get transcriptRecording() {
    return this.#transcription.recording;
  }

  get transcriptRoomId() {
    return this.#transcription.roomId;
  }

  get transcriptEntries() {
    return this.#transcription.entries;
  }

  get transcriptEntriesRoomId() {
    return this.#transcription.entriesRoomId;
  }

  get transcriptStartedAt() {
    return this.#transcription.startedAt;
  }

  get remoteStreams() {
    manuallyTrack(this.remoteStreamsRevision);
    return this.#remoteStreamRegistry.allStreams();
  }

  get remoteScreenAudioStreams() {
    manuallyTrack(this.remoteStreamsRevision);
    return this.#remoteStreamRegistry.allScreenAudioStreams();
  }

  get activeRemoteScreenAudioStreams() {
    manuallyTrack(this.remoteStreamsRevision);
    const rooms = this.liveRooms?.rooms;
    return this.#remoteStreamRegistry
      .allScreenAudioStreams()
      .filter((stream) => {
        const participant = this.#remoteStreamRegistry.participantFor(stream);
        if (!participant || !this.#isMeshRoom(participant.roomId)) {
          return true;
        }
        const room = rooms?.find?.((entry) => entry.id === participant.roomId);
        const participants =
          room?.active_participants ??
          this.liveRooms?.roomById(participant.roomId)?.active_participants ??
          [];
        return (
          participants.find(
            (entry) => Number(entry?.id) === Number(participant.userId)
          )?.is_screen_sharing === true
        );
      });
  }

  get hasActiveRoom() {
    return !!this.activeRoomId;
  }

  get activeRoom() {
    return this.activeRoomId
      ? this.liveRooms?.roomById(this.activeRoomId)
      : null;
  }

  get canToggleMute() {
    return (
      this.hasActiveRoom &&
      !this.pttEnabled &&
      this.#canPublishMediaIn(this.activeRoomId)
    );
  }

  get canToggleCamera() {
    return (
      this.hasActiveRoom &&
      (this.localCameraActive ||
        (this.connectionStateFor(this.activeRoomId) === "connected" &&
          this.cameraPermissionGranted &&
          this.canPublishCamera(this.activeRoomId)))
    );
  }

  // --- Video & screen sharing ---

  get screenShareSupported() {
    return !!navigator.mediaDevices?.getDisplayMedia;
  }

  get localCameraStream() {
    return this.#localVideo.cameraStream;
  }

  get localScreenStream() {
    return this.#localVideo.screenStream;
  }

  get localCameraActive() {
    return this.#localVideo.cameraActive || this.localVideoKind === "camera";
  }

  get localScreenActive() {
    return this.#localVideo.screenActive || this.localVideoKind === "screen";
  }

  get hasLocalVideo() {
    return this.localCameraActive || this.localScreenActive;
  }

  get localVideoStream() {
    return this.#localVideo.stream;
  }

  get localVideoKind() {
    return this.#localVideo.kind;
  }

  get videoBlurEnabled() {
    return this.#localVideo.blurEnabled;
  }

  get videoBlurAmount() {
    return this.#localVideo.blurAmount;
  }

  get videoInputDeviceId() {
    return this.#localVideo.inputDeviceId;
  }

  // Whether the site allows background blur; distinct from browser support
  // so the UI can tell "turned off by admin" apart from "can't run here".
  get videoBlurAvailable() {
    return !!this.siteSettings.live_video_background_blur_enabled;
  }

  get videoBlurSupported() {
    return this.#localVideo.blurSupported;
  }

  get activeVideoProcessorId() {
    return this.#localVideo.activeProcessorId;
  }

  get localCameraTrack() {
    return this.#localVideo.cameraTrack;
  }

  get localScreenTrack() {
    return this.#localVideo.screenTrack;
  }

  get localVideoTrack() {
    return this.#localVideo.track;
  }

  get localScreenAudioTrack() {
    return this.#localVideo.screenAudioTrack;
  }

  // --- Local recording ---

  get localRecordingBusy() {
    return this.#localRecording.busy;
  }

  get maxFileTransferSize() {
    return fileTransferMaxSize(
      this.siteSettings.live_file_transfer_max_size_mb
    );
  }

  get fileTransfers() {
    return this.#fileTransfers.transfers;
  }

  // Joining without a microphone, a failed stage promotion capture, or a room
  // type change can leave the user allowed to speak without a captured
  // microphone.
  get #microphoneDeferred() {
    return (
      !!this.activeRoomId &&
      !this.localStream &&
      this.#canPublishMediaIn(this.activeRoomId)
    );
  }

  // A rejected publish leaves a captured microphone the SFU never received.
  get #microphoneUnpublished() {
    return (
      !!this.localStream &&
      this.#livekit.sessionFor(this.activeRoomId)?.microphonePublished === false
    );
  }

  setNoiseSuppressionMode(mode) {
    return this.#localAudio.setNoiseSuppressionMode(mode);
  }

  setEchoCancellation(enabled) {
    return this.#localAudio.setEchoCancellation(enabled);
  }

  setAutoGainControl(enabled) {
    return this.#localAudio.setAutoGainControl(enabled);
  }

  setInputDevice(deviceId) {
    return this.#localAudio.setInputDevice(deviceId);
  }

  setGateThreshold(value) {
    return this.#localAudio.setGateThreshold(value);
  }

  reconcileVideoEffects() {
    return this.#localVideo.reconcileEffects();
  }

  reconcileAudioProcessors() {
    return this.#localAudio.reconcileAudioProcessors();
  }

  toggleSubtitles() {
    this.#transcription.toggle();
  }

  @action
  setSttModel(model) {
    this.#transcription.setSttModel(model);
  }

  isTranscribingRoom(roomId) {
    return this.#transcription.isTranscribingRoom(roomId);
  }

  toggleTranscriptRecording(roomId) {
    this.#transcription.toggleRecording(roomId);
  }

  openTranscriptDraft() {
    return this.#transcription.openDraft();
  }

  isRecordingLocally(roomId) {
    return this.#localRecording.isRecording(roomId);
  }

  startLocalRecording(roomId, displayStream = null) {
    return this.#localRecording.start(roomId, displayStream);
  }

  stopLocalRecording() {
    return this.#localRecording.stop();
  }

  captionsFor(roomId) {
    return this.#transcription.captionsFor(roomId);
  }

  remoteStreamsFor(roomId) {
    manuallyTrack(this.remoteStreamsRevision);
    return this.#remoteStreamRegistry.streamsFor(roomId);
  }

  // The server-attested session participant actions (hand raising, state
  // changes) must carry to be accepted.
  participantSessionIdFor(roomId) {
    return this.#roomSessions.get(roomId);
  }

  remoteStreamFor(roomId, userId) {
    manuallyTrack(this.remoteStreamsRevision);
    return this.#remoteStreamRegistry.streamFor(roomId, userId);
  }

  remoteScreenStreamFor(roomId, userId) {
    manuallyTrack(this.remoteStreamsRevision);
    return this.#remoteStreamRegistry.screenStreamFor(roomId, userId);
  }

  connectionStateFor(roomId) {
    manuallyTrack(this.connectionRevision);
    if (this.#connectingRoomIds.has(roomId)) {
      return "connecting";
    }
    if (this.#activeRoomIds.has(roomId)) {
      return "connected";
    }
    return "idle";
  }

  isActiveRoom(roomId) {
    return Number(this.activeRoomId) === Number(roomId);
  }

  isLivekitRoom(roomId) {
    return this.#roomTransports.get(roomId) === "livekit";
  }

  canSendFile(roomId, userId) {
    return (
      this.#canInitiateFileTransfer(roomId, userId) &&
      this.#fileTransfers.canSend(roomId, userId)
    );
  }

  canSendFileType(name) {
    return isAuthorizedFileName(
      name,
      !!this.currentUser?.staff,
      this.siteSettings
    );
  }

  canReceiveFile(roomId, userId) {
    return !!(
      this.#fileTransferEligible(roomId, userId) &&
      this.liveRooms
        ?.roomById(roomId)
        ?.active_participants?.some(
          (participant) =>
            Number(participant.id) === Number(userId) &&
            participant.can_send_files === true
        )
    );
  }

  sendFile(roomId, userId, file) {
    if (!this.#canInitiateFileTransfer(roomId, userId)) {
      throw new Error("File transfer unavailable");
    }
    return this.#fileTransfers.send(roomId, userId, file);
  }

  getReceivedFile(id) {
    return this.#fileTransfers.getReceivedFile(id);
  }

  acceptFileTransfer(id) {
    this.#fileTransfers.accept(id);
  }

  rejectFileTransfer(id) {
    this.#fileTransfers.reject(id);
  }

  cancelFileTransfer(id) {
    this.#fileTransfers.cancel(id);
  }

  dismissFileTransfer(id) {
    this.#fileTransfers.dismiss(id);
  }

  dismissFinishedFileTransfers() {
    this.#fileTransfers.dismissFinished();
  }

  // Peer-level diagnostics only exist for mesh rooms; in SFU rooms the single
  // server connection is owned by the SFU client library.
  canDiagnoseConnection(roomId) {
    return (
      this.connectionStateFor(roomId) === "connected" &&
      this.#isMeshRoom(roomId)
    );
  }

  async connectionDiagnostics(roomId) {
    const room = this.liveRooms.roomById(roomId);
    return {
      room,
      transport: this.#roomTransports.get(roomId) ?? "mesh",
      iceTransportPolicy: this.iceTransportPolicy,
      local: collectLocalInfo(this.localStream),
      peers: await collectPeers({
        room,
        currentUserId: this.currentUser?.id,
        peerManager: this.#peerManager,
        shouldMaintainPeer: (userId) =>
          this.#meshSignals.shouldMaintainPeerConnection(roomId, userId),
        playbackFor: (userId) =>
          this.#participantAudio.playbackFor(roomId, userId),
      }),
      collectedAt: Date.now(),
    };
  }

  probeIceServers() {
    return probeIceServers(this.iceServers);
  }

  async join(room) {
    if (!room?.id) {
      return;
    }

    // Several call controls can request a join. Once this room already owns
    // a media session, a second request would connect another LiveKit client
    // with the same user identity and evict the first one.
    if (
      this.#activeRoomIds.has(room.id) ||
      this.#connectingRoomIds.has(room.id)
    ) {
      return;
    }

    unlockAudio();

    // Confirmed before any join state is touched, so cancelling leaves
    // nothing to unwind.
    const meshPrivacyConfirmed = await confirmMeshPrivacy(room, {
      currentUser: this.currentUser,
      modal: this.modal,
      siteSettings: this.siteSettings,
    });
    if (!meshPrivacyConfirmed) {
      return;
    }

    // Whatever call loop was sounding (ringtone on an answered call, waiting
    // tone when hopping rooms) is over once a join starts.
    stopCallSounds();

    // Left pending, a recent leave's teardown would wipe this join's session
    for (const [timer, teardown] of this.#deferredTeardownTimers) {
      clearTimeout(timer);
      teardown();
    }
    this.#deferredTeardownTimers.clear();

    // Bump the join revision so any in-flight join for a different room
    // will detect it has been superseded and abort.
    const revision = ++this.#joinRevision;

    this.#connectingRoomIds.add(room.id);
    this.#bumpConnectionRevision();

    // Leave rooms that are already active.
    for (const activeRoomId of this.#activeRoomIds) {
      if (activeRoomId !== room.id) {
        this.leave({ id: activeRoomId }, { keepLocalStream: true });
      }
    }

    // Abort any other in-progress joins (still in connecting state).
    for (const connectingId of this.#connectingRoomIds) {
      if (connectingId !== room.id) {
        this.#connectingRoomIds.delete(connectingId);
        this.#teardownRoom(connectingId);
      }
    }

    liveLog.info(`[live] joining room ${room.id}`);

    this.#registerRoomHandler(room.id);
    // Recordings already running when we join are shown by the indicator;
    // only ones started afterwards are announced.
    this.#localRecording.trackRecorders(
      room.id,
      this.liveRooms.roomById(room.id)?.active_participants
    );

    let response;

    try {
      const joinData = {};
      if (
        !this.autoStatusEnabled ||
        !this.siteSettings.live_auto_status_enabled
      ) {
        joinData.skip_status = true;
      }
      const invitedBy = consumePendingInviteRef(room);
      if (invitedBy) {
        joinData.invited_by = invitedBy;
      }
      // Carrying the live session makes a duplicated join idempotent on the
      // server: it refreshes the existing grant instead of rotating it.
      const existingSessionId = this.#roomSessions.get(room.id);
      if (existingSessionId) {
        joinData.participant_session_id = existingSessionId;
      }
      response = await ajax(`/live/rooms/${room.id}/join`, {
        type: "POST",
        data: joinData,
      });
    } catch {
      liveLog.warn("[live] failed to join room");
      this.#handleJoinFailure(room.id);
      return;
    }

    if (this.#joinRevision !== revision) {
      ajax(`/live/rooms/${room.id}/leave`, {
        type: "DELETE",
        data: { participant_session_id: response?.participant_session_id },
      });
      return;
    }

    liveLog.info("[live] join response received");

    this.#roomTransports.set(room.id, response?.transport ?? "mesh");
    if (this.#isMeshRoom(room.id)) {
      this.liveRooms?.subscribeToSignals(
        room.id,
        response?.signal_message_bus_last_id
      );
    }
    if (response?.participant_session_id) {
      this.#roomSessions.set(room.id, response.participant_session_id);
    }
    this.#iceConfig = response?.ice ?? this.#iceConfig;

    const joinedRoom = response?.room;
    if (joinedRoom) {
      // The join response is serialized as the (now participating) user, so
      // it carries the per-user chat fields the directory payloads gate off —
      // fold it in so the room page sees them.
      this.liveRooms?.upsertRoom?.(joinedRoom);
    }
    const isStageListener =
      joinedRoom?.room_type === "stage" && !this.#canSpeakInRoom(joinedRoom);

    let joinedWithoutMic = false;
    if (!isStageListener && !this.localStream) {
      const acquired = await this.#localAudio.acquireMicrophone();
      if (!acquired) {
        joinedWithoutMic = true;
      }
    }

    if (this.#joinRevision !== revision) {
      ajax(`/live/rooms/${room.id}/leave`, {
        type: "DELETE",
        data: { participant_session_id: this.#roomSessions.get(room.id) },
      });
      return;
    }

    this.#roomTypes.set(room.id, joinedRoom?.room_type || "open");
    if (isStageListener || !this.localStream) {
      this.#setMicEnabled(false);
    } else {
      this.#setMicEnabled(!this.pttEnabled);
    }

    // Only mark the room as active after microphone acquisition settles.
    // This prevents incoming MessageBus signals from creating peer
    // connections before localStream is available (race condition that
    // caused audio to fail on first join).
    this.#activeRoomIds.add(room.id);
    this.#setActiveRoomId(room.id);
    this.#syncCameraPermission();

    if (!this.#isMeshRoom(room.id)) {
      const connected = await this.#livekit.connect(
        room,
        response?.livekit,
        revision
      );
      if (!connected) {
        return;
      }
    }

    this.#addLocalParticipant(room.id);
    if (!isStageListener && !this.localStream) {
      this.#broadcastMuteState();
    }

    if (this.localStream) {
      this.#audioMonitor.ensure(
        room.id,
        this.currentUser?.id,
        this.localStream,
        true
      );
    }

    this.#heartbeat.start(room.id);
    this.#idleTracker.start();

    let latestParticipants = null;

    // Serialize initial snapshot/signal replay with #roomMessageQueue so live
    // MessageBus events cannot interleave while join finishes activating.
    await this.#roomMessageQueue.enqueue(room.id, async () => {
      if (
        !this.#activeRoomIds.has(room.id) ||
        this.#joinRevision !== revision
      ) {
        return;
      }

      latestParticipants =
        this.#connectingParticipantSnapshots.get(room.id) ??
        response?.room?.active_participants;
      this.#connectingParticipantSnapshots.delete(room.id);

      const rawQueuedSignals = this.#connectingSignalQueue.get(room.id) || [];
      this.#connectingSignalQueue.delete(room.id);
      const queuedSignals = coalesceQueuedSignals(rawQueuedSignals);

      if (latestParticipants) {
        await this.#roster.handleParticipants(
          room.id,
          { participants: latestParticipants },
          { offeringPeerIds: offerSenderIds(queuedSignals) }
        );
      }

      if (this.#isMeshRoom(room.id)) {
        for (const payload of queuedSignals) {
          await this.#meshSignals.handle(room.id, payload);
        }
      }

      this.#connectingRoomIds.delete(room.id);
      this.#bumpConnectionRevision();
    });

    if (!this.#activeRoomIds.has(room.id) || this.#joinRevision !== revision) {
      return;
    }

    if (joinedWithoutMic && this.#activeRoomIds.has(room.id)) {
      reportJoinedWithoutMic(this.#localAudio.lastAcquisitionError, {
        toasts: this.toasts,
      });
    }

    if (this.pttEnabled && !isStageListener) {
      this.#pttManager.startListening();
    }

    if (this.isWatchingRoom(room.id)) {
      this.setWatching(room.id, true);
    }

    playConnectedSound(this.currentUser?.chat_sound);

    // Joining an ephemeral call room alone while someone is still being rung
    // means the other side hasn't picked up yet: loop the waiting tone until
    // a peer arrives or the last ring runs out. Merely being alone isn't
    // enough — rejoining a call everyone has left must stay silent.
    const others = (latestParticipants || []).filter(
      (participant) => Number(participant?.id) !== this.currentUser?.id
    );
    const now = Date.now();
    const ringing = activeRingingEntries(joinedRoom, now);
    if (joinedRoom?.ephemeral && others.length === 0 && ringing.length > 0) {
      const lastRingEndsAt =
        Math.max(...ringing.map((entry) => entry.notified_at * 1000)) +
        RING_SECONDS * 1000;
      startWaitingSound(lastRingEndsAt - now, this.currentUser?.chat_sound);
    }
  }

  leave(room, options = {}) {
    if (!room?.id) {
      return;
    }

    this.#fileTransfers.leave(room.id);
    const keepLocalStream = options.keepLocalStream === true;
    // Local-only teardown: everything below runs except DELETE /leave. Used
    // when the server must not close the presence/session that now belongs
    // to someone else (e.g. a newer tab after DUPLICATE_IDENTITY).
    const skipServer = options.skipServer === true;
    const wasConnecting = this.#connectingRoomIds.has(room.id);
    const wasConnected = this.#activeRoomIds.has(room.id);

    if (this.hasLocalVideo && (wasConnected || wasConnecting)) {
      this.#localVideo.stop({ broadcast: false }).catch(() => {});
    }
    this.#clearObsState(room.id);
    this.#localRecording.stopIfRecording(room.id);

    if (wasConnecting) {
      this.#joinRevision++;
    }

    // Hanging up while still ringing (caller waiting alone) ends the ring.
    stopCallSounds();
    this.#connectingParticipantSnapshots.delete(room.id);
    this.#connectingSignalQueue.delete(room.id);
    this.#pttManager.resetActive();
    this.pttActive = false;
    if (!skipServer) {
      // The session id lets the server drop a leave from a stale tab whose
      // session a newer join has already superseded.
      ajax(`/live/rooms/${room.id}/leave`, {
        type: "DELETE",
        data: { participant_session_id: this.#roomSessions.get(room.id) },
      });
    }
    this.#connectingRoomIds.delete(room.id);
    this.#activeRoomIds.delete(room.id);
    this.#clearActiveRoomId(room.id);
    this.#bumpConnectionRevision();

    if (wasConnected && !keepLocalStream) {
      playDisconnectedSound(this.currentUser?.chat_sound);
    }
    this.#removeLocalParticipant(room.id);
    this.#heartbeat.stop(room.id);

    if (this.#activeRoomIds.size === 0) {
      this.#idleTracker.stop();
      this.#pttManager.stopListening();
    }

    const teardown = () => {
      this.#audioMonitor.teardown(room.id, this.currentUser?.id);
      this.#teardownRoom(room.id);

      if (!keepLocalStream && this.#activeRoomIds.size === 0) {
        this.#localAudio.stop();
      }
    };

    if (wasConnected && !keepLocalStream) {
      const timer = setTimeout(() => {
        this.#deferredTeardownTimers.delete(timer);
        teardown();
      }, 500);
      this.#deferredTeardownTimers.set(timer, teardown);
    } else {
      teardown();
    }
  }

  @action
  attachStream(stream, element) {
    if (!element || !stream) {
      return;
    }

    const audioTrackId = stream.getAudioTracks?.()?.[0]?.id ?? null;

    if (element.srcObject === stream) {
      if (
        !this.#boundAudioTrackIds.has(element) ||
        this.#boundAudioTrackIds.get(element) === audioTrackId
      ) {
        this.#boundAudioTrackIds.set(element, audioTrackId);
        return;
      }
      element.srcObject = null;
    }

    this.#boundAudioTrackIds.set(element, audioTrackId);
    element.srcObject = stream;
    element.autoplay = true;
    element.playsInline = true;

    const isLocal = stream === this.localStream;
    if (isLocal) {
      element.muted = true;
      element.volume = 0;
    } else {
      const participant = this.#remoteStreamRegistry.participantFor(stream);
      if (participant) {
        const { roomId, userId, screenAudio } = participant;
        this.#participantAudio.trackElement(
          roomId,
          userId,
          element,
          screenAudio ? "screen" : "live"
        );
        this.#participantAudio.apply(roomId, userId);
      }
      applyOutputDevice(element, this.outputDeviceId);
    }

    if (typeof element.play === "function") {
      try {
        const playPromise = element.play();
        playPromise?.catch?.((error) => {
          if (error?.name === "NotAllowedError") {
            schedulePlaybackResume(element, this.#pendingPlaybackElements);
          } else {
            liveLog.warn("[live] audio element failed to play");
          }
        });
      } catch (error) {
        if (error?.name === "NotAllowedError") {
          schedulePlaybackResume(element, this.#pendingPlaybackElements);
        } else {
          liveLog.warn("[live] audio element failed to play");
        }
      }
    }
  }

  @action
  detachStream(stream, element) {
    if (!element || !stream) {
      return;
    }

    this.#boundAudioTrackIds.delete(element);

    if (element.srcObject === stream) {
      element.srcObject = null;
    }

    const participant = this.#remoteStreamRegistry.participantFor(stream);
    if (participant) {
      const { roomId, userId, screenAudio } = participant;
      this.#participantAudio.untrackElement(
        roomId,
        userId,
        screenAudio ? "screen" : "live"
      );
    }
  }

  setParticipantVolume(roomId, userId, volume) {
    this.#participantAudio.setVolume(roomId, userId, volume);
  }

  getParticipantVolume(roomId, userId) {
    return this.#participantAudio.volumeFor(roomId, userId);
  }

  toggleParticipantMute(roomId, userId) {
    const newMutedState = this.#participantAudio.toggleMuted(roomId, userId);
    this.liveRooms?.setParticipantMuted(roomId, userId, newMutedState);
    return newMutedState;
  }

  isParticipantMuted(roomId, userId) {
    return this.#participantAudio.isMuted(roomId, userId);
  }

  async toggleMute() {
    if (this.pttEnabled) {
      return;
    }
    if (this.activeRoomId && !this.#canPublishMediaIn(this.activeRoomId)) {
      return;
    }

    if (
      this.#microphoneDeferred ||
      (!this.audioEnabled && this.#microphoneUnpublished)
    ) {
      if (!(await this.#acquireDeferredMicrophone())) {
        return;
      }
    } else {
      this.#setMicEnabled(!this.audioEnabled);
    }

    if (this.audioEnabled) {
      playUnmuteSound(this.currentUser?.chat_sound);
      this.#idleTracker.wasAutoMuted = false;
      this.#idleTracker.resetActivity();
    } else {
      playMuteSound(this.currentUser?.chat_sound);
    }

    if (this.audioEnabled && this.deafened) {
      this.deafened = false;
      this.#participantAudio.applyAll();
    }

    this.#broadcastMuteState();
  }

  toggleDeafen() {
    this.deafened = !this.deafened;

    if (this.deafened) {
      playDeafenSound(this.currentUser?.chat_sound);
    } else {
      playUndeafenSound(this.currentUser?.chat_sound);
    }

    if (this.deafened) {
      this.#setMicEnabled(false);
    } else if (
      !this.activeRoomId ||
      this.#canPublishMediaIn(this.activeRoomId)
    ) {
      this.#setMicEnabled(!this.pttEnabled);
    }

    this.#participantAudio.applyAll();

    this.#broadcastMuteState();
  }

  async acceptSpeakInvitation(roomId) {
    try {
      await ajax(`/live/rooms/${roomId}/accept_speak_invitation`, {
        type: "POST",
        data: { participant_session_id: this.#roomSessions.get(roomId) },
      });
    } catch (error) {
      popupAjaxError(error);
    }
  }

  async declineSpeakInvitation(roomId) {
    try {
      await ajax(`/live/rooms/${roomId}/invite_to_speak`, {
        type: "DELETE",
        data: { participant_session_id: this.#roomSessions.get(roomId) },
      });
    } catch (error) {
      popupAjaxError(error);
    }
  }

  async stepDownFromStage(roomId) {
    try {
      await ajax(`/live/rooms/${roomId}/step_down`, {
        type: "POST",
        data: { participant_session_id: this.#roomSessions.get(roomId) },
      });
    } catch (error) {
      popupAjaxError(error);
    }
  }

  // --- Quality tiers ---

  // Effective tier: the user's stored preference clamped by the room's
  // optional cap and the site setting cap. Passing no roomId (settings modal
  // opened outside a call) clamps against the site cap only.
  effectiveVoiceQuality(roomId = this.activeRoomId) {
    return clampQuality(
      this.voiceQuality,
      this.#roomQualityCap(roomId),
      this.siteSettings.live_max_voice_quality
    );
  }

  effectiveCameraQuality(roomId = this.activeRoomId) {
    return clampQuality(
      this.cameraQuality,
      this.#roomQualityCap(roomId),
      this.siteSettings.live_max_camera_quality
    );
  }

  effectiveScreenQuality(roomId = this.activeRoomId) {
    return clampQuality(
      this.screenQuality,
      this.#roomQualityCap(roomId),
      this.siteSettings.live_max_screen_share_quality
    );
  }

  allowedVoiceQualityTiers(roomId = this.activeRoomId) {
    return allowedQualityTiers(
      this.#roomQualityCap(roomId),
      this.siteSettings.live_max_voice_quality
    );
  }

  allowedCameraQualityTiers(roomId = this.activeRoomId) {
    return allowedQualityTiers(
      this.#roomQualityCap(roomId),
      this.siteSettings.live_max_camera_quality
    );
  }

  allowedScreenQualityTiers(roomId = this.activeRoomId) {
    return allowedQualityTiers(
      this.#roomQualityCap(roomId),
      this.siteSettings.live_max_screen_share_quality
    );
  }

  @action
  setVoiceQuality(tier) {
    this.voiceQuality = tier;
    setPreferredVoiceQuality(tier);
    this.#applyVoiceQualityToPeers();
  }

  @action
  setCameraQuality(tier) {
    this.cameraQuality = tier;
    setPreferredCameraQuality(tier);
    this.#localVideo.refreshQuality();
  }

  @action
  setScreenQuality(tier) {
    this.screenQuality = tier;
    setPreferredScreenQuality(tier);
    this.#localVideo.refreshQuality();
  }

  @action
  setScreenContent(content) {
    this.screenContent = content;
    setPreferredScreenContent(content);
    this.#localVideo.refreshQuality({ contentHintChanged: true });
  }

  // --- Device selection & input sensitivity ---

  setOutputDevice(deviceId) {
    this.outputDeviceId = deviceId;
    setPreferredOutputDeviceId(deviceId);
    this.#participantAudio.setOutputDevice(deviceId);
  }

  videoAllowedIn(room) {
    return this.#mediaAllowedIn(room, room?.video_allowed);
  }

  screenShareAllowedIn(room) {
    return this.#mediaAllowedIn(room, room?.screen_share_allowed);
  }

  ingressAllowedIn(room) {
    return !!(
      this.siteSettings.live_livekit_ingress_enabled &&
      this.#mediaAllowedIn(room, room?.ingress_allowed)
    );
  }

  isObsActiveIn(roomId) {
    return Number(this.obsIngress?.roomId) === Number(roomId);
  }

  isObsConnectedIn(roomId) {
    return this.isObsActiveIn(roomId) && !!this.obsIngress?.connected;
  }

  canUseObsIngress(roomId) {
    const room = this.liveRooms?.roomById(roomId);
    if (
      !room ||
      !this.#activeRoomIds.has(roomId) ||
      this.#isMeshRoom(roomId) ||
      !this.ingressAllowedIn(room)
    ) {
      return false;
    }

    if (this.hasLocalVideo || this.isObsActiveIn(roomId)) {
      return true;
    }

    return (
      this.videoPublisherCount(roomId) <
      this.siteSettings.live_video_max_publishers
    );
  }

  async startObsIngress(roomId) {
    if (this.hasLocalVideo) {
      await this.#localVideo.stop();
    }

    const response = await ajax(`/live/rooms/${roomId}/ingress`, {
      type: "POST",
      data: {
        participant_session_id: this.#roomSessions.get(roomId),
      },
    });
    const ingress = response?.ingress;
    this.obsIngress = {
      roomId,
      ingressId: ingress.ingress_id,
      protocol: ingress.protocol,
      url: ingress.url,
      streamKey: ingress.stream_key,
      transcoding: ingress.transcoding,
      connected: false,
    };
    return this.obsIngress;
  }

  async stopObsIngress(
    roomId = this.obsIngress?.roomId,
    { skipServer = false } = {}
  ) {
    const targetRoomId = roomId ?? this.obsIngress?.roomId;

    if (!skipServer && targetRoomId) {
      await ajax(`/live/rooms/${targetRoomId}/ingress`, {
        type: "DELETE",
        data: {
          participant_session_id: this.#roomSessions.get(targetRoomId),
          clear_screen_state: !this.localScreenActive,
        },
      });
    }

    this.#clearObsState(targetRoomId);

    if (targetRoomId && !this.localScreenActive) {
      this.liveRooms?.setParticipantVideoState(
        targetRoomId,
        this.currentUser?.id,
        { is_screen_sharing: false }
      );
    }
  }

  // Matches the server's cap, which counts only present members.
  videoPublisherCount(roomId) {
    const room = this.liveRooms?.roomById(roomId);
    return (room?.active_participants || []).filter(
      (participant) =>
        !participant?.reconnecting &&
        (participant?.is_video_on || participant?.is_screen_sharing)
    ).length;
  }

  canPublishCamera(roomId) {
    return this.#canPublishIn(roomId, (room) => this.videoAllowedIn(room));
  }

  canPublishScreen(roomId) {
    return this.#canPublishIn(roomId, (room) =>
      this.screenShareAllowedIn(room)
    );
  }

  canPublish(kind, roomId) {
    return kind === "screen"
      ? this.canPublishScreen(roomId)
      : this.canPublishCamera(roomId);
  }

  async toggleCamera() {
    const userId = this.currentUser?.id;
    if (!this.localCameraActive && this.#cameraRestorePromise) {
      this.#setCameraPreferred(false, userId);
      this.#queuedCameraRestoreRoomId = null;
      await this.#cameraRestorePromise;
      if (this.localCameraActive) {
        await this.#localVideo.stopCamera();
      }
      return;
    }

    const cameraWasActive = this.localCameraActive;
    if (cameraWasActive) {
      this.#setCameraPreferred(false, userId);
    } else if (this.isObsActiveIn(this.activeRoomId)) {
      try {
        await this.stopObsIngress(this.activeRoomId);
      } catch (error) {
        popupAjaxError(error);
        return;
      }
    }

    const result = await this.#localVideo.toggleCamera();

    if (!cameraWasActive && this.localCameraActive) {
      this.#setCameraPreferred(true, userId);
    }
    this.#localRecording.sync();

    return result;
  }

  async toggleScreenShare() {
    const screenWasActive = this.localScreenActive;
    // Start capture before stopping OBS so Firefox keeps the click's transient
    // activation alive for getDisplayMedia.
    const result = await this.#localVideo.toggleScreenShare();
    if (
      !screenWasActive &&
      this.localScreenActive &&
      this.isObsActiveIn(this.activeRoomId)
    ) {
      try {
        await this.stopObsIngress(this.activeRoomId);
      } catch (error) {
        popupAjaxError(error);
        return;
      }
    }
    this.#localRecording.sync();

    if (
      screenWasActive &&
      !this.localScreenActive &&
      !this.localCameraActive &&
      this.watchingRoomId
    ) {
      this.#restorePreferredCamera(this.watchingRoomId);
    }

    return result;
  }

  @action
  toggleKeepCameraWhileScreenSharing() {
    this.setKeepCameraWhileScreenSharing(!this.keepCameraWhileScreenSharing);
  }

  @action
  setKeepCameraWhileScreenSharing(enabled) {
    this.keepCameraWhileScreenSharing = !!enabled;
    try {
      if (this.keepCameraWhileScreenSharing) {
        localStorage.removeItem(KEEP_CAMERA_WHILE_SCREEN_SHARING_KEY);
      } else {
        localStorage.setItem(KEEP_CAMERA_WHILE_SCREEN_SHARING_KEY, "false");
      }
    } catch {
      // ignore storage errors
    }

    if (
      !this.keepCameraWhileScreenSharing &&
      this.localCameraActive &&
      (this.localScreenActive || this.isObsActiveIn(this.activeRoomId))
    ) {
      this.#localVideo.stopCamera().catch(() => {});
    }
  }

  toggleVideoBlur() {
    return this.#localVideo.toggleBlur();
  }

  setVideoBlurAmount(value) {
    this.#localVideo.setBlurAmount(value);
  }

  setVideoInputDevice(deviceId) {
    return this.#localVideo.setInputDevice(deviceId);
  }

  // A page and a widget can overlap during route transitions. Neither owns the
  // other surface's subscription: only the last release may stop watching.
  acquireVideoWatch(roomId, { keepVideo } = {}) {
    const token = {};
    let watchers = this.#videoWatchers.get(roomId);
    if (!watchers) {
      watchers = new Set();
      this.#videoWatchers.set(roomId, watchers);
    }
    watchers.add(token);
    if (watchers.size === 1) {
      this.#scheduleWatchUpdate(roomId);
    }

    return () => {
      if (!watchers.delete(token)) {
        return;
      }
      if (!watchers.size) {
        this.#scheduleWatchUpdate(roomId, keepVideo);
      }
    };
  }

  isWatchingRoom(roomId) {
    return (
      this.#videoWatchers.get(roomId)?.size > 0 ||
      this.watchingRoomId === roomId
    );
  }

  setWatching(roomId, watching, options = {}) {
    if (watching) {
      this.watchingRoomId = roomId;
    } else if (this.watchingRoomId === roomId) {
      this.watchingRoomId =
        [...this.#videoWatchers].findLast(
          ([, watchers]) => watchers.size
        )?.[0] ?? null;
    }

    if (!this.#activeRoomIds.has(roomId)) {
      return;
    }

    // The room page used to hold the only controls that stop a camera or
    // screen share, so leaving it stopped publishing. A persistent call widget
    // is also a visible control surface; when it is present, route changes can
    // keep video alive without leaving capture running invisibly.
    const keepVideo = options.keepVideo === true;
    const stoppingVideo = !watching && !keepVideo && this.hasLocalVideo;
    if (stoppingVideo) {
      this.#localVideo.stop({ broadcast: false }).catch(() => {
        liveLog.warn("[live] failed to stop video on page leave");
      });
    }

    const localState = { watching_video: watching };
    const data = { watching };
    if (stoppingVideo) {
      localState.is_video_on = false;
      localState.is_screen_sharing = false;
      data.video = false;
      data.screen = false;
    }

    this.liveRooms?.setParticipantVideoState(
      roomId,
      this.currentUser?.id,
      localState
    );

    data.participant_session_id = this.#roomSessions.get(roomId);
    ajax(`/live/rooms/${roomId}/state`, {
      type: "POST",
      data,
    }).catch(() => {});

    // The roster flag above drives tiles on both transports; on the SFU the
    // watching state additionally gates the actual video subscriptions.
    if (!this.#isMeshRoom(roomId)) {
      this.#livekit.sessionFor(roomId)?.setVideoSubscriptionsEnabled(watching);
    }

    if (watching) {
      if (this.#cameraRestorePromise) {
        this.#queuedCameraRestoreRoomId = roomId;
      }
      this.#restorePreferredCamera(roomId);
    } else if (this.#queuedCameraRestoreRoomId === roomId) {
      this.#queuedCameraRestoreRoomId = null;
    }
  }

  @action
  attachVideoStream(stream, element) {
    if (!element || !stream) {
      return;
    }

    const videoTrackId = stream.getVideoTracks?.()?.[0]?.id ?? null;

    if (element.srcObject !== stream) {
      element.srcObject = stream;
    } else if (
      this.#boundVideoTrackIds.has(element) &&
      this.#boundVideoTrackIds.get(element) !== videoTrackId
    ) {
      element.srcObject = null;
      element.srcObject = stream;
    }

    this.#boundVideoTrackIds.set(element, videoTrackId);

    // Remote audio plays through the voice canvas sinks; video elements stay
    // muted so the same stream never produces doubled audio.
    element.muted = true;
    element.autoplay = true;
    element.playsInline = true;

    try {
      element.play?.()?.catch?.(() => {});
    } catch {
      // ignore playback errors; the element retries on user interaction
    }
  }

  enablePtt() {
    this.#pttManager.enable();
    this.pttEnabled = true;
    this.pttActive = false;

    this.#setMicEnabled(false);
    this.#broadcastMuteState();

    if (this.#activeRoomIds.size > 0) {
      this.#pttManager.startListening();
    }
  }

  disablePtt() {
    this.#pttManager.disable();
    this.pttEnabled = false;
    this.pttActive = false;

    if (!this.activeRoomId || this.#canPublishMediaIn(this.activeRoomId)) {
      this.#setMicEnabled(true);
    }
    this.#broadcastMuteState();
  }

  setPttKey(keyCode) {
    if (!this.#pttManager.setKey(keyCode)) {
      return false;
    }
    this.pttKey = keyCode;
    return true;
  }

  toggleAutoStatus() {
    this.autoStatusEnabled = !this.autoStatusEnabled;
    try {
      localStorage.setItem(
        "voice_auto_status_enabled",
        this.autoStatusEnabled ? "true" : "false"
      );
    } catch {
      // ignore storage errors
    }

    if (!this.autoStatusEnabled && this.#activeRoomIds.size > 0) {
      ajax("/user-status.json", { type: "DELETE" }).catch(() => {});
    }
  }

  toggleCallWidgetHidden() {
    this.setCallWidgetHidden(!this.callWidgetHidden);
  }

  setCallWidgetHidden(hidden) {
    this.callWidgetHidden = hidden;
    try {
      localStorage.setItem(
        "voice_call_widget_hidden",
        hidden ? "true" : "false"
      );
    } catch {
      // ignore storage errors
    }
  }

  #scheduleWatchUpdate(roomId, keepVideo) {
    cancel(this.#watchUpdates.get(roomId));
    if (this.isDestroying) {
      return;
    }
    // Coalesce render/teardown in either order, outside tracked rendering.
    this.#watchUpdates.set(
      roomId,
      next(() => {
        this.#watchUpdates.delete(roomId);
        const watching = this.#videoWatchers.get(roomId)?.size > 0;
        if (!watching) {
          this.#videoWatchers.delete(roomId);
        }
        this.setWatching(roomId, watching, {
          keepVideo: keepVideo ?? this.isActiveRoom(roomId),
        });
      })
    );
  }

  #setActiveRoomId(roomId) {
    this.activeRoomId = roomId ?? null;
  }

  #clearActiveRoomId(roomId) {
    if (Number(this.activeRoomId) !== Number(roomId)) {
      return;
    }

    this.activeRoomId = this.#activeRoomIds.values().next().value ?? null;
  }

  #canSpeakInRoom(room) {
    return participantCanSpeak(room, this.currentUser?.id);
  }

  // The server-computed right, re-checked against the two things a broadcast
  // can change under a live call: the room's own media flag (a per-user right
  // is absent from anonymously-scoped broadcasts, so it survives them stale)
  // and the caller's stage role.
  #mediaAllowedIn(room, allowed) {
    return !!(
      allowed &&
      room?.video_enabled &&
      (room?.room_type !== "stage" || this.#canSpeakInRoom(room))
    );
  }

  #canPublishIn(roomId, allowedIn) {
    const room = this.liveRooms?.roomById(roomId);
    if (!room || !allowedIn(room)) {
      return false;
    }
    if (!this.#activeRoomIds.has(roomId)) {
      return false;
    }
    if (this.hasLocalVideo || this.isObsActiveIn(roomId)) {
      return true;
    }
    return (
      this.videoPublisherCount(roomId) <
      this.siteSettings.live_video_max_publishers
    );
  }

  // The serialized flag is fixed at page load, but rosters are re-broadcast at
  // least every minute, so a revocation reaches the sender without a reload.
  #canInitiateFileTransfer(roomId, userId) {
    const self = this.liveRooms
      ?.roomById(roomId)
      ?.active_participants?.find(
        (participant) => Number(participant.id) === Number(this.currentUser?.id)
      );
    return !!(
      this.currentUser?.live_can_send_files &&
      self?.can_send_files !== false &&
      authorizesOneOrMoreExtensions(
        !!this.currentUser.staff,
        this.siteSettings
      ) &&
      this.#fileTransferEligible(roomId, userId)
    );
  }

  #participant(roomId, userId) {
    return this.liveRooms
      ?.roomById(roomId)
      ?.active_participants?.find(
        (participant) => Number(participant.id) === Number(userId)
      );
  }

  #fileTransferEligible(roomId, userId) {
    return !!(
      this.site.live_file_transfers_available &&
      this.currentUser?.id &&
      this.#activeRoomIds.has(roomId) &&
      this.#isMeshRoom(roomId) &&
      Number(userId) !== Number(this.currentUser?.id) &&
      this.liveRooms
        ?.roomById(roomId)
        ?.active_participants?.some(
          (participant) => Number(participant.id) === Number(userId)
        )
    );
  }

  #isMeshRoom(roomId) {
    return (this.#roomTransports.get(roomId) ?? "mesh") === "mesh";
  }

  #cameraEnabledKey(userId) {
    return `${CAMERA_ENABLED_KEY_PREFIX}-${userId}`;
  }

  #cameraPreferred(userId = this.currentUser?.id) {
    if (!userId) {
      return false;
    }

    try {
      return this.keyValueStore.get(this.#cameraEnabledKey(userId)) === "true";
    } catch {
      return false;
    }
  }

  #setCameraPreferred(enabled, userId = this.currentUser?.id) {
    if (!userId) {
      return;
    }

    try {
      if (enabled) {
        this.keyValueStore.set({
          key: this.#cameraEnabledKey(userId),
          value: "true",
        });
      } else {
        this.keyValueStore.remove(this.#cameraEnabledKey(userId));
      }
    } catch {
      // A storage failure must not interfere with the camera control.
    }
  }

  #restorePreferredCamera(roomId) {
    const userId = this.currentUser?.id;
    if (
      this.#cameraRestorePromise ||
      !this.#activeRoomIds.has(roomId) ||
      this.watchingRoomId !== roomId ||
      this.localCameraActive ||
      (this.localScreenActive && !this.keepCameraWhileScreenSharing) ||
      this.isObsActiveIn(roomId) ||
      !this.#cameraPreferred(userId) ||
      !this.canPublishCamera(roomId)
    ) {
      return;
    }

    const restorePromise = this.#localVideo
      .start("camera", {
        silent: true,
        shouldContinue: () =>
          this.currentUser?.id === userId &&
          this.#activeRoomIds.has(roomId) &&
          this.watchingRoomId === roomId &&
          (!this.localScreenActive || this.keepCameraWhileScreenSharing) &&
          this.#cameraPreferred(userId) &&
          this.canPublishCamera(roomId),
      })
      .catch(() => {
        liveLog.warn("[live] failed to restore preferred camera state");
      });
    this.#cameraRestorePromise = restorePromise;

    restorePromise.finally(() => {
      if (this.#cameraRestorePromise === restorePromise) {
        this.#cameraRestorePromise = null;
      }

      const queuedRoomId = this.#queuedCameraRestoreRoomId;
      this.#queuedCameraRestoreRoomId = null;
      if (queuedRoomId && this.watchingRoomId === queuedRoomId) {
        this.#restorePreferredCamera(queuedRoomId);
      } else if (this.watchingRoomId && this.watchingRoomId !== roomId) {
        this.#restorePreferredCamera(this.watchingRoomId);
      }
    });
  }

  async #acquireMicrophoneWithFeedback() {
    const acquired = await this.#localAudio.acquireMicrophone();
    if (!acquired) {
      reportMicAcquisitionFailure(this.#localAudio.lastAcquisitionError, {
        modal: this.modal,
        toasts: this.toasts,
      });
    }
    return acquired;
  }

  #setMicEnabled(enabled) {
    // Nothing to enable while capture is deferred; only an explicit unmute
    // acquires the microphone.
    enabled &&= !this.#microphoneDeferred;
    this.audioEnabled = enabled;
    if (enabled) {
      this.#localAudio.enableInputTracks();
    }
    for (const track of this.localStream?.getAudioTracks() || []) {
      track.enabled = enabled;
    }
    if (enabled) {
      this.#livekit.unmuteMicrophone();
    }
  }

  async #acquireDeferredMicrophone() {
    if (this.#acquiringDeferredMicrophone) {
      return false;
    }

    this.#acquiringDeferredMicrophone = true;
    try {
      const acquired = await this.#roster.acquireDeferredMicrophone(
        this.activeRoomId
      );
      if (acquired) {
        await this.#applyVoiceQualityToPeers();
      }
      return acquired;
    } finally {
      this.#acquiringDeferredMicrophone = false;
    }
  }

  #isShowingRoomPage(roomId) {
    const slug = this.liveRooms?.roomById(roomId)?.slug;
    const currentRoute = this.router.currentRoute;
    return (
      !!slug &&
      currentRoute?.name === "live-room" &&
      currentRoute?.params?.slug === slug
    );
  }

  #roomQualityCap(roomId) {
    return this.liveRooms?.roomById(roomId)?.max_quality_profile;
  }

  async #applyVoiceQualityToPeers() {
    for (const [roomId] of this.#peerManager.allPeerConnections()) {
      await applyVoiceQuality(
        this.#peerManager.micSendersFor(roomId),
        this.effectiveVoiceQuality(roomId)
      );
    }
  }

  #firstActiveRoomId() {
    for (const roomId of this.#activeRoomIds) {
      return roomId;
    }
    return null;
  }

  // Room state updates in liveRooms; this only surfaces the change to
  // people in the call. The moderator who pressed the button gets no toast —
  // their button state already changed under their pointer.
  #handleRecordingChanged(payload) {
    const startedBySelf =
      payload.recording?.started_by?.id === this.currentUser?.id;

    if (payload.recording) {
      if (!startedBySelf) {
        this.toasts.default({
          duration: "extra-long",
          data: {
            icon: "record-vinyl",
            message: i18n("live.room.recording_started_toast"),
          },
        });
      }
    } else {
      this.toasts.default({
        duration: "long",
        data: { message: i18n("live.room.recording_stopped_toast") },
      });
    }
  }

  #handleRoomUpdated(roomId) {
    const room = this.liveRooms?.roomById(roomId);
    if (!room) {
      return;
    }

    const previousType = this.#roomTypes.get(roomId);
    const nextType = room.room_type || "open";
    if (previousType && previousType !== nextType) {
      this.#roomTypes.set(roomId, nextType);
      this.#roster.handleRoomTypeChange(roomId, nextType);
      return;
    }

    if (this.isObsActiveIn(roomId) && !this.ingressAllowedIn(room)) {
      this.#clearObsState(roomId);
      if (!this.hasLocalVideo) {
        this.toasts.default({
          duration: "long",
          data: { message: i18n("live.video.room_disabled") },
        });
      }
    }

    if (!this.hasLocalVideo) {
      return;
    }

    const stopCamera = this.localCameraActive && !this.videoAllowedIn(room);
    const stopScreen =
      this.localScreenActive && !this.screenShareAllowedIn(room);

    if (stopCamera && stopScreen) {
      this.#localVideo.stop().catch(() => {});
    } else if (stopCamera) {
      this.#localVideo.stopCamera().catch(() => {});
    } else if (stopScreen) {
      this.#localVideo.stopScreen().catch(() => {});
    }

    if (stopCamera || stopScreen) {
      this.toasts.default({
        duration: "long",
        data: { message: i18n("live.video.room_disabled") },
      });
    }
  }

  #handleForceMute(roomId, payload) {
    if (Number(payload.user_id) !== this.currentUser?.id) {
      return;
    }

    this.#setMicEnabled(false);
    playMuteSound(this.currentUser?.chat_sound);
    this.liveRooms?.setParticipantMuted(roomId, this.currentUser?.id, true);
    this.toasts.default({
      duration: "long",
      data: { message: i18n("live.stage.muted_by_moderator") },
    });
  }

  // --- Private orchestration ---

  #broadcastMuteState() {
    for (const roomId of this.#activeRoomIds) {
      const canPublish = this.#canPublishMediaIn(roomId);
      const muted = !canPublish || !this.audioEnabled;
      this.liveRooms?.setParticipantMuted(roomId, this.currentUser?.id, muted);
      this.liveRooms?.setParticipantDeafened(
        roomId,
        this.currentUser?.id,
        this.deafened
      );

      ajax(`/live/rooms/${roomId}/toggle_mute`, {
        type: "POST",
        data: {
          muted,
          deafened: this.deafened,
          participant_session_id: this.#roomSessions.get(roomId),
        },
      }).catch(() => {});
    }
  }

  #registerRoomHandler(roomId) {
    if (this.#roomHandlerCallbacks.has(roomId)) {
      return;
    }

    const callback = (payload) => this.#handleRoomMessage(roomId, payload);
    this.liveRooms.registerRoomHandler(roomId, callback);
    this.#roomHandlerCallbacks.set(roomId, callback);
  }

  #teardownRoom(roomId) {
    this.#fileTransfers.leave(roomId);
    this.#connectingParticipantSnapshots.delete(roomId);
    this.#connectingSignalQueue.delete(roomId);
    this.#roomTransports.delete(roomId);
    this.#roomTypes.delete(roomId);
    this.#roomSessions.delete(roomId);
    this.#presencePending.clearAll(roomId);
    this.#clearObsState(roomId);
    this.#livekit.disconnectRoom(roomId);

    const callback = this.#roomHandlerCallbacks.get(roomId);
    if (callback) {
      this.liveRooms?.unregisterRoomHandler(roomId, callback);
      this.#roomHandlerCallbacks.delete(roomId);
    }

    this.#peerManager.destroyRoom(roomId);
    this.#removeAllRemoteStreams(roomId);
    this.#audioMonitor.teardownRoom(roomId);
    this.#signaling.clearForRoom(roomId);
    this.#signaling.clearHttpQueue(roomId);
    this.#roomMessageQueue.clear(roomId);
    this.#transcription.stopIfTranscribing(roomId);
    this.#localRecording.stopIfRecording(roomId);
    this.#localRecording.forgetRoom(roomId);
    this.liveReactions.clearRoom(roomId);
  }

  #handleRoomMessage(roomId, payload) {
    if (this.isDestroying) {
      return;
    }

    // Serialize all message processing per room to prevent async
    // handlers from interleaving (e.g. concurrent participant broadcasts,
    // signals arriving mid-peer-setup, role changes overlapping signals).
    this.#roomMessageQueue
      .enqueue(roomId, () => {
        if (this.isDestroying) {
          return;
        }
        return this.#processRoomMessage(roomId, payload);
      })
      .catch(() => {
        liveLog.warn("[live] failed to process room message");
      });
  }

  async #processRoomMessage(roomId, payload) {
    liveLog.info(
      `[live] 📨 MessageBus message: room=${roomId}, active=${this.#activeRoomIds.has(roomId)}`
    );

    if (
      !this.#activeRoomIds.has(roomId) ||
      this.#connectingRoomIds.has(roomId)
    ) {
      if (
        payload.type === "participants" &&
        this.#connectingRoomIds.has(roomId)
      ) {
        this.#connectingParticipantSnapshots.set(
          roomId,
          payload.participants || []
        );
      } else if (
        payload.type === "signal" &&
        this.#connectingRoomIds.has(roomId)
      ) {
        const queue = this.#connectingSignalQueue.get(roomId) || [];
        queue.push(payload);
        this.#connectingSignalQueue.set(roomId, queue);
      } else if (
        payload.type === "kicked" &&
        this.#connectingRoomIds.has(roomId)
      ) {
        this.#handleKicked(roomId);
      }
      return;
    }

    if (payload.type === "signal") {
      // Mesh-only: non-mesh transports never exchange WebRTC signals.
      if (this.#isMeshRoom(roomId)) {
        await this.#meshSignals.handle(roomId, payload);
      }
    } else if (payload.type === "participants") {
      this.#announceLocalRecorders(roomId, payload.participants);
      await this.#roster.handleParticipants(roomId, payload);
    } else if (payload.type === "role_change") {
      await this.#roster.handleRoleChange(roomId, payload);
      if (Number(payload.user_id) === this.currentUser?.id) {
        if (
          payload.role !== "speaker" &&
          payload.role !== "moderator" &&
          this.isObsActiveIn(roomId)
        ) {
          this.#clearObsState(roomId);
        }
        // The server resets the roster's mute flag on a role change; push to
        // talk or a mic that never started can leave it out of step.
        this.liveRooms?.setParticipantRole(
          roomId,
          payload.user_id,
          payload.role
        );
        this.#broadcastMuteState();
      }
    } else if (payload.type === "hand_raise") {
      this.#roster.handleHandRaise(roomId, payload);
    } else if (payload.type === "speak_invitation") {
      this.#roster.handleSpeakInvitation(roomId, payload);
    } else if (payload.type === "force_mute") {
      this.#handleForceMute(roomId, payload);
    } else if (payload.type === "reaction") {
      this.liveReactions.receive(roomId, payload);
      // Recorded from the broadcast, our own included, so the transcript holds
      // exactly what everyone in the call saw.
      this.#transcription.recordReaction(
        roomId,
        payload.user_id,
        payload.username,
        payload.emoji
      );
    } else if (payload.type === "kicked") {
      this.#handleKicked(roomId);
    } else if (payload.type === "chat_disabled") {
      this.toasts.default({
        duration: "extra-long",
        data: { message: i18n("live.chat.disabled_for_group_call") },
      });
    } else if (payload.type === "room_updated") {
      this.#handleRoomUpdated(roomId);
    } else if (payload.type === "recording") {
      this.#handleRecordingChanged(payload);
    }
  }

  // Everything the call's participants hear: the local mic as sent (after
  // noise suppression, mute and push-to-talk), every remote mic, and any
  // shared screen audio, ours included.
  #localRecordingAudioTracks(roomId) {
    return [
      ...(this.localStream?.getAudioTracks() || []),
      this.localScreenAudioTrack,
      ...this.#remoteStreamRegistry
        .streamsFor(roomId)
        .flatMap((stream) => stream.getAudioTracks()),
      ...this.#remoteStreamRegistry
        .screenAudioStreamsFor(roomId)
        .flatMap((stream) => stream.getAudioTracks()),
    ].filter(Boolean);
  }

  // Server recordings announce themselves with a toast; local ones get the
  // same treatment so nobody is recorded without being told.
  #announceLocalRecorders(roomId, participants) {
    for (const username of this.#localRecording.trackRecorders(
      roomId,
      participants
    )) {
      this.toasts.default({
        duration: "extra-long",
        data: {
          icon: "record-vinyl",
          message: i18n("live.local_recording.started_toast", { username }),
        },
      });
    }
  }

  #handleKicked(roomId) {
    liveLog.info(`[live] kicked from room ${roomId}`);
    this.leave({ id: roomId });
  }

  #currentUserParticipant() {
    if (!this.currentUser) {
      return null;
    }

    return {
      id: this.currentUser.id,
      username: this.currentUser.username,
      name: this.currentUser.name,
      avatar_template: this.currentUser.avatar_template,
    };
  }

  #addLocalParticipant(roomId) {
    const participant = this.#currentUserParticipant();
    if (!participant) {
      return;
    }

    participant.is_muted = !this.audioEnabled;
    participant.is_deafened = this.deafened;
    participant.is_video_on = this.localCameraActive;
    participant.is_screen_sharing = this.localScreenActive;
    participant.watching_video = this.isWatchingRoom(roomId);

    const room = this.liveRooms?.roomById(roomId);
    if (room?.membership?.role_name) {
      participant.role = room.membership.role_name;
    }

    this.liveRooms?.addParticipant(roomId, participant);
  }

  #removeLocalParticipant(roomId) {
    if (!this.currentUser) {
      return;
    }

    this.liveRooms?.removeParticipant(roomId, this.currentUser.id);
  }

  // Mesh receive-side media boundary: only register (and therefore play) a
  // remote track the sender's server-attested role, entitlements and the
  // room's media policy allow. On LiveKit the SFU enforces publish
  // permissions instead.
  #registerRemoteTrack(
    roomId,
    userId,
    track,
    streams,
    receiver = null,
    options = undefined
  ) {
    const room = this.liveRooms?.roomById(roomId);
    const mesh = this.#isMeshRoom(roomId);
    if (
      !remoteTrackAllowed(room, userId, track, streams, {
        mesh,
        mediaKind: options?.mediaKind,
      })
    ) {
      liveLog.warn(
        `[live] dropping ${track?.kind} track from peer: not allowed to publish in room ${roomId}`
      );
      // A pre-negotiated video or screen-audio receiver keeps one track for
      // the connection's lifetime, so stopping it would leave the sender dark
      // even once allowed. Left unregistered, it is never played.
      if (track?.kind === "audio" && streams?.length) {
        try {
          track.stop();
        } catch {
          // a remote track may already be ended
        }
      }
      return;
    }

    this.#remoteStreamRegistry.register(
      roomId,
      userId,
      track,
      streams,
      receiver,
      options
    );
  }

  // Whether the local user may attach media to peers in this room. Honest
  // stage listeners keep their pre-negotiated transceivers receive-only;
  // the receiving side's #registerRemoteTrack is the actual boundary.
  #canPublishMediaIn(roomId) {
    const room = this.liveRooms?.roomById(roomId);
    return !room || this.#canSpeakInRoom(room);
  }

  #clearObsState(roomId) {
    if (this.isObsActiveIn(roomId)) {
      this.obsIngress = null;
    }
    if (Number(this.#localObsVideoRoomId) === Number(roomId)) {
      this.#localObsVideoRoomId = null;
      this.localObsVideoStream = null;
    }
  }

  #setLocalObsVideoTrack(roomId, track) {
    if (track && this.#activeRoomIds.has(roomId)) {
      this.#localObsVideoRoomId = roomId;
      this.localObsVideoStream = new MediaStream([track]);
    } else if (
      !track &&
      (!roomId ||
        Number(this.#localObsVideoRoomId) === Number(roomId) ||
        this.isObsActiveIn(roomId))
    ) {
      this.#localObsVideoRoomId = null;
      this.localObsVideoStream = null;
    }
  }

  #handleSelfObsStateChange(roomId, connected) {
    if (!this.#activeRoomIds.has(roomId)) {
      return;
    }

    if (this.isObsActiveIn(roomId)) {
      this.obsIngress = { ...this.obsIngress, connected };
    }

    if (!connected && this.localScreenActive) {
      return;
    }

    const localState = {
      is_screen_sharing: connected,
      ...(connected ? { is_video_on: false } : {}),
    };
    this.liveRooms?.setParticipantVideoState(
      roomId,
      this.currentUser?.id,
      localState
    );

    const data = {
      screen: connected,
      ...(connected ? { video: false } : {}),
      participant_session_id: this.#roomSessions.get(roomId),
    };
    ajax(`/live/rooms/${roomId}/state`, {
      type: "POST",
      data,
    }).catch(() => {});
  }

  #removeAllRemoteStreams(roomId) {
    this.#transcription.detachRoom(roomId);
    this.#remoteStreamRegistry
      .clearRoom(roomId)
      .forEach((userId) => this.#audioMonitor.teardown(roomId, userId));
  }

  #removeRemoteStream(roomId, remoteUserId) {
    if (!this.#remoteStreamRegistry.remove(roomId, remoteUserId)) {
      return;
    }

    this.#transcription.detach(roomId, remoteUserId);
    this.#audioMonitor.teardown(roomId, remoteUserId);
    this.#participantAudio.untrackElement(roomId, remoteUserId);
  }

  #bumpConnectionRevision() {
    this.connectionRevision++;
  }

  #heartbeatPayload(roomId) {
    const data = {
      participant_session_id: this.#roomSessions.get(roomId),
    };
    if (this.idleState !== this.#idleTracker.lastBroadcastedIdleState) {
      data.idle_state = this.idleState;
      this.#idleTracker.lastBroadcastedIdleState = this.idleState;
    }
    return data;
  }

  #handleJoinFailure(roomId) {
    this.#connectingRoomIds.delete(roomId);
    this.#bumpConnectionRevision();
    this.#activeRoomIds.delete(roomId);
    this.#heartbeat.stop(roomId);
    this.#removeLocalParticipant(roomId);
    this.#teardownRoom(roomId);

    if (this.#activeRoomIds.size === 0) {
      if (this.hasLocalVideo) {
        this.#localVideo.stop({ broadcast: false }).catch(() => {});
      }
      this.#localAudio.stop();
    }
  }

  #syncLocalStreamState() {
    this.#applyLocalTrackState(this.localStream);

    if (!this.currentUser?.id) {
      return;
    }

    for (const roomId of this.#activeRoomIds) {
      if (this.localStream) {
        this.#audioMonitor.ensure(
          roomId,
          this.currentUser.id,
          this.localStream,
          true
        );
      } else {
        this.#audioMonitor.teardown(roomId, this.currentUser.id);
      }
    }

    this.#transcription.syncLocalTap();
    this.#localRecording.sync();
  }

  #applyLocalTrackState(stream) {
    for (const track of stream?.getAudioTracks?.() || []) {
      track.enabled = this.audioEnabled;
    }
  }

  async #replaceTrackOnAllPeers() {
    const newTrack = this.localStream?.getAudioTracks()?.[0];
    if (!newTrack) {
      return;
    }

    await this.#livekit.replaceAudioTrack(newTrack);
    await this.#peerManager.replaceMicTrack(newTrack);
  }

  // --- Idle tracker callbacks ---

  #handleIdleStateChange(newState, wasAfk) {
    if (newState === "active" && this.idleState !== "active") {
      this.idleState = "active";
      this.#idleTracker.lastBroadcastedIdleState = null;

      for (const roomId of this.#activeRoomIds) {
        this.liveRooms?.setParticipantIdleState(
          roomId,
          this.currentUser?.id,
          "active"
        );
      }

      if (wasAfk && this.#idleTracker.wasAutoMuted) {
        this.toasts.success({
          duration: "long",
          data: {
            message: i18n("live.idle.auto_muted"),
            actions: [
              {
                label: i18n("live.idle.click_to_unmute"),
                class: "btn-primary",
                action: () => this.toggleMute(),
              },
            ],
          },
        });
      }
    } else if (newState === "idle" && this.idleState !== "idle") {
      this.idleState = "idle";
      this.#idleTracker.lastBroadcastedIdleState = null;

      for (const roomId of this.#activeRoomIds) {
        this.liveRooms?.setParticipantIdleState(
          roomId,
          this.currentUser?.id,
          "idle"
        );
      }
    }
  }

  #handleAutoMute() {
    if (this.idleState !== "afk") {
      this.idleState = "afk";
      this.#idleTracker.lastBroadcastedIdleState = null;

      if (this.audioEnabled) {
        this.#setMicEnabled(false);
        this.#broadcastMuteState();
      }

      for (const roomId of this.#activeRoomIds) {
        this.liveRooms?.setParticipantIdleState(
          roomId,
          this.currentUser?.id,
          "afk"
        );
      }
    }
  }

  #handleIdleDisconnect() {
    const roomNames = [];
    for (const roomId of this.#activeRoomIds) {
      const room = this.liveRooms?.roomById(roomId);
      if (room) {
        roomNames.push(room.name);
      }
    }

    for (const roomId of [...this.#activeRoomIds]) {
      this.leave({ id: roomId });
    }

    const name = roomNames[0] || "the room";
    this.toasts.default({
      duration: "extra-long",
      data: { message: i18n("live.idle.disconnected", { room: name }) },
    });
  }

  // --- Push-to-Talk ---

  #handlePttPress() {
    if (this.activeRoomId && !this.#canPublishMediaIn(this.activeRoomId)) {
      return;
    }
    if (this.#microphoneDeferred || this.#microphoneUnpublished) {
      // The first press only captures; the key was likely released by the
      // time the microphone is ready.
      this.#acquireDeferredMicrophone();
      return;
    }
    this.pttActive = true;
    this.#setMicEnabled(true);
    this.#broadcastMuteState();
  }

  #handlePttRelease() {
    this.pttActive = false;
    this.#setMicEnabled(false);
  }

  #syncCameraPermission() {
    if (this.#cameraPermissionStatus) {
      this.cameraPermissionGranted =
        this.#cameraPermissionStatus.state === "granted";
      return Promise.resolve(this.cameraPermissionGranted);
    }

    if (this.#cameraPermissionSyncPromise) {
      return this.#cameraPermissionSyncPromise;
    }

    const sync = this.#queryCameraPermission().finally(() => {
      if (this.#cameraPermissionSyncPromise === sync) {
        this.#cameraPermissionSyncPromise = null;
      }
    });
    this.#cameraPermissionSyncPromise = sync;
    return sync;
  }

  async #queryCameraPermission() {
    if (!navigator.permissions?.query) {
      this.cameraPermissionGranted = false;
      return false;
    }

    try {
      const status = await navigator.permissions.query({ name: "camera" });
      if (this.isDestroying) {
        return false;
      }
      this.#attachCameraPermissionStatus(status);
      return this.cameraPermissionGranted;
    } catch {
      if (!this.isDestroying) {
        this.cameraPermissionGranted = false;
      }
      return false;
    }
  }

  #attachCameraPermissionStatus(status) {
    this.#detachCameraPermissionStatus();
    this.#cameraPermissionStatus = status;
    this.cameraPermissionGranted = status.state === "granted";
    this.#cameraPermissionChangeHandler = () => {
      if (this.isDestroying) {
        return;
      }
      this.cameraPermissionGranted = status.state === "granted";
    };
    status.addEventListener?.("change", this.#cameraPermissionChangeHandler);
  }

  #detachCameraPermissionStatus() {
    if (this.#cameraPermissionStatus && this.#cameraPermissionChangeHandler) {
      this.#cameraPermissionStatus.removeEventListener?.(
        "change",
        this.#cameraPermissionChangeHandler
      );
    }
    this.#cameraPermissionStatus = null;
    this.#cameraPermissionChangeHandler = null;
  }
}
