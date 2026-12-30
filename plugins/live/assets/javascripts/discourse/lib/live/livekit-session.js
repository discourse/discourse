import liveLog from "discourse/plugins/live/discourse/lib/live/logger";
import { liveAssetAppUrl } from "./live-assets.js";
// LiveKit room session.
//
// One instance per active room on the "livekit" transport, owned by the
// live-webrtc service. Bridges the vendored livekit-client SDK to the
// same callbacks PeerManager uses, so the remote-media registry and every
// UI component work unchanged on both transports. Callback-injected in the
// same style as PeerManager; a fake SDK module can be injected via `loadSdk`
// (or the module-level test override), which is what makes it unit-testable.
import {
  cameraEncodingFor,
  cameraSimulcastLayersFor,
  screenEncodingFor,
  voiceBitrateFor,
} from "./video-quality.js";

// The SDK bundle sits in the plugin's public dir, which static asset CDNs
// never receive. Anchor to the page URL because this compiled chunk may
// itself be served from a CDN origin, and a dynamic import() of a bare path
// would resolve against the chunk's origin, not the site's. The loaded
// module stays resident so rejoins are instant; never evaluated for mesh
// rooms. The bundle keeps a .js extension (despite being ESM) because
// module scripts require a JavaScript MIME type and neither Rails' static
// file server nor stock nginx maps .mjs to one.
let sdkPromise = null;
let sdkLoaderOverride = null;

// Reconnect ladder: wait entry N, then mint a fresh token and connect.
let reconnectDelaysMs = [0, 1000, 2000];

async function defaultLoadSdk() {
  sdkPromise ||= import(
    /* @vite-ignore */ liveAssetAppUrl("livekit/livekit-client.js")
  );

  try {
    return await sdkPromise;
  } catch (error) {
    // Allow a retry after a transient failure (e.g. offline asset fetch).
    sdkPromise = null;
    throw error;
  }
}

export function setLivekitSdkLoaderForTesting(loader) {
  sdkLoaderOverride = loader;
  sdkPromise = null;
}

export function setLivekitReconnectDelaysForTesting(delays) {
  reconnectDelaysMs = delays ?? [0, 1000, 2000];
}

function wait(ms) {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

// Publish ceilings mirror the mesh sender ladder's top rungs for the active
// quality tier and the capture-time caps; simulcast gives the SFU lower
// layers to hand to constrained subscribers instead of the mesh's
// per-watcher encoder ladder. Unlike the mesh, higher tiers here cost the
// publisher a single encode regardless of viewer count.
// Content audio: higher Opus ceiling than the speech default so screen audio
// doesn't sound underwater.
const SCREEN_AUDIO_BITRATE = 128_000;
// Camera subscriptions step down simulcast layers at the same publisher
// counts where the mesh ladder steps down its rungs.
const MEDIUM_LAYER_PUBLISHER_THRESHOLD = 3;
const LOW_LAYER_PUBLISHER_THRESHOLD = 6;
// Fallback when the capture track doesn't report its dimensions.
const DEFAULT_CAMERA_DIMENSIONS = { width: 1280, height: 720 };
const OBS_IDENTITY_PATTERN = /^obs:([1-9]\d*)$/;

export default class LivekitRoomSession {
  // Cheap pre-load check so obviously unsupported browsers fail with a
  // translated toast instead of a dynamic-import error; the SDK's own
  // isBrowserSupported() runs again after the bundle loads.
  static isBrowserSupported() {
    return (
      typeof RTCPeerConnection !== "undefined" &&
      typeof WebSocket !== "undefined"
    );
  }

  #roomId;
  #currentUserId;
  #loadSdk;
  #getLocalStream;
  #getLocalCameraTrack;
  #getLocalScreenTrack;
  #getLocalScreenAudioTrack;
  #getVideoPublisherCount;
  #onTrack;
  #onParticipantGone;
  #onParticipantMediaGone;
  #onLocalObsVideoTrack;
  #onSelfObsStateChange;
  #onDisconnected;
  #onConnectionChange;
  #mintToken;
  #getQualityTiers;

  #sdk = null;
  #room = null;
  #micPublication = null;
  #cameraPublication = null;
  #screenVideoPublication = null;
  #screenAudioPublication = null;
  #watchingVideo = false;
  #closed = false;
  #reconnecting = false;
  #agentIdentities = new Map();
  #videoSyncQueue = Promise.resolve();

  constructor({
    roomId,
    currentUserId,
    loadSdk,
    getLocalStream,
    getLocalCameraTrack,
    getLocalScreenTrack,
    getLocalVideoTrack,
    getLocalScreenAudioTrack,
    getLocalVideoKind,
    getVideoPublisherCount,
    onTrack,
    onParticipantGone,
    onParticipantMediaGone = () => {},
    onLocalObsVideoTrack = () => {},
    onSelfObsStateChange = () => {},
    onDisconnected,
    onConnectionChange,
    mintToken,
    getQualityTiers,
  }) {
    this.#roomId = roomId;
    this.#currentUserId = currentUserId;
    this.#loadSdk = loadSdk ?? sdkLoaderOverride ?? defaultLoadSdk;
    this.#getLocalStream = getLocalStream;
    this.#getLocalCameraTrack =
      getLocalCameraTrack ??
      (() =>
        getLocalVideoKind?.() === "camera" ? getLocalVideoTrack?.() : null);
    this.#getLocalScreenTrack =
      getLocalScreenTrack ??
      (() =>
        getLocalVideoKind?.() === "screen" ? getLocalVideoTrack?.() : null);
    this.#getLocalScreenAudioTrack = getLocalScreenAudioTrack;
    this.#getVideoPublisherCount = getVideoPublisherCount;
    this.#onTrack = onTrack;
    this.#onParticipantGone = onParticipantGone;
    this.#onParticipantMediaGone = onParticipantMediaGone;
    this.#onLocalObsVideoTrack = onLocalObsVideoTrack;
    this.#onSelfObsStateChange = onSelfObsStateChange;
    this.#onDisconnected = onDisconnected;
    this.#onConnectionChange = onConnectionChange;
    this.#mintToken = mintToken;
    this.#getQualityTiers = getQualityTiers;
  }

  // A rejected publish is logged, not raised, so callers that must know the
  // microphone reached the room check here.
  get microphonePublished() {
    return !!this.#micPublication;
  }

  async connect(wsUrl, token) {
    this.#sdk ||= await this.#loadSdk();

    if (
      typeof this.#sdk.isBrowserSupported === "function" &&
      !this.#sdk.isBrowserSupported()
    ) {
      const error = new Error("LiveKit is not supported in this browser");
      error.unsupportedBrowser = true;
      throw error;
    }

    // adaptiveStream keys quality off attached-element visibility, which is
    // incompatible with service-owned elements (it would pause "invisible"
    // video); subscriber-side quality is managed explicitly instead.
    const room = new this.#sdk.Room({
      adaptiveStream: false,
      dynacast: true,
    });

    this.#wireRoomEvents(room);

    try {
      await room.connect(wsUrl, token);
    } catch (error) {
      room.removeAllListeners?.();
      throw error;
    }

    // The session may have been torn down while the connect was in flight
    // (superseded join, leave); adopting the room now would leave a ghost
    // connection to the SFU that nothing owns.
    if (this.#closed) {
      room.removeAllListeners?.();
      try {
        await room.disconnect();
      } catch {
        // Nothing to clean up.
      }
      return;
    }

    this.#room = room;
    this.#micPublication = null;
    this.#cameraPublication = null;
    this.#screenVideoPublication = null;
    this.#screenAudioPublication = null;
    await this.#publishMicrophone();

    // A ladder reconnect lands on a fresh Room; whatever camera and/or screen
    // share was live before the drop must be republished.
    await this.syncLocalVideo({
      cameraTrack: this.#getLocalCameraTrack?.(),
      screenTrack: this.#getLocalScreenTrack?.(),
      screenAudioTrack: this.#getLocalScreenAudioTrack?.(),
    });

    const selfObs = room.remoteParticipants?.get?.(
      `obs:${this.#currentUserId}`
    );
    if (selfObs) {
      this.#onSelfObsStateChange(this.#roomId, true);
      selfObs.trackPublications?.forEach((publication) => {
        this.#applyDesiredSubscription(publication, selfObs);
        if (
          publication?.isSubscribed &&
          publication?.track?.kind === "video" &&
          this.#watchingVideo
        ) {
          this.#applySubscriberQuality(publication, selfObs);
          this.#onLocalObsVideoTrack(
            this.#roomId,
            publication.track.mediaStreamTrack
          );
        }
      });
    }
  }

  async disconnect() {
    this.#closed = true;
    const room = this.#room;
    this.#room = null;
    this.#micPublication = null;
    this.#cameraPublication = null;
    this.#screenVideoPublication = null;
    this.#screenAudioPublication = null;

    try {
      await room?.disconnect();
    } catch {
      // The room may already be closed; nothing to clean up.
    }
  }

  // NS toggle, mic device switch, and gate crossings produce a brand-new
  // outgoing track; move the live publication onto it.
  async replaceAudioTrack(track) {
    if (!this.#room || !track) {
      return;
    }

    if (this.#micPublication?.track) {
      await this.#micPublication.track.replaceTrack(track);
    } else {
      await this.#publishMicrophone();
    }
  }

  // A moderator's mute lands on the publication itself, which flipping
  // track.enabled cannot undo: the SFU keeps dropping the track until the
  // publisher unmutes it through the SDK.
  async unmuteMicrophone() {
    if (this.#micPublication?.isMuted) {
      await this.#micPublication.unmute();
    }
  }

  // Brings the camera, screen-video, and screen-audio publications in line
  // with the local capture state. The mesh equivalent gates per watching peer;
  // on the SFU media is published once and receive gating moves to the
  // subscriber side.
  //
  // Serialized: roster updates re-sync while a publish is still in flight,
  // and an overlapping call would see no publication yet and publish the
  // same capture track a second time.
  syncLocalVideo(tracksOrVideoTrack, legacyScreenAudioTrack, legacyKind) {
    let cameraTrack = null;
    let screenTrack = null;
    let screenAudioTrack = null;

    if (
      tracksOrVideoTrack &&
      typeof tracksOrVideoTrack === "object" &&
      ("cameraTrack" in tracksOrVideoTrack ||
        "screenTrack" in tracksOrVideoTrack ||
        "screenAudioTrack" in tracksOrVideoTrack)
    ) {
      cameraTrack = tracksOrVideoTrack.cameraTrack ?? null;
      screenTrack = tracksOrVideoTrack.screenTrack ?? null;
      screenAudioTrack = tracksOrVideoTrack.screenAudioTrack ?? null;
    } else if (legacyKind === "screen") {
      screenTrack = tracksOrVideoTrack ?? null;
      screenAudioTrack = legacyScreenAudioTrack ?? null;
    } else if (legacyKind === "camera") {
      cameraTrack = tracksOrVideoTrack ?? null;
    }

    const run = async () => {
      if (!this.#room) {
        return;
      }

      await this.#syncCameraPublication(cameraTrack);
      await this.#syncScreenVideoPublication(screenTrack);
      await this.#syncScreenAudioPublication(
        screenTrack ? screenAudioTrack : null
      );
    };

    const result = this.#videoSyncQueue.then(run, run);
    this.#videoSyncQueue = result.catch(() => {});
    return result;
  }

  // Receive gating for the watching state: non-watchers unsubscribe from
  // camera, screen, and screen-audio publications so they cost no downlink.
  // Microphones are never gated. Publications created while not watching are
  // caught by the TrackPublished and TrackSubscribed handlers.
  setVideoSubscriptionsEnabled(watching) {
    this.#watchingVideo = !!watching;

    this.#room?.remoteParticipants?.forEach((participant) => {
      participant.trackPublications?.forEach((publication) => {
        this.#applyDesiredSubscription(publication, participant);
      });
    });
  }

  // Re-picks simulcast layers for current subscriptions; called when the
  // room's video publisher count changes.
  updateSubscriberQuality() {
    this.#room?.remoteParticipants?.forEach((participant) => {
      participant.trackPublications?.forEach((publication) => {
        if (publication?.isSubscribed) {
          this.#applySubscriberQuality(publication, participant);
        }
      });
    });
  }

  // Role changes flip whether the local user may hold a live microphone
  // publication; re-evaluate against the current local stream. The media
  // session itself survives the role change (unlike mesh peer rebuilds).
  async refreshPublications() {
    if (!this.#room) {
      return;
    }

    const track = this.#getLocalStream?.()?.getAudioTracks?.()?.[0];

    if (!track) {
      const publication = this.#micPublication;
      this.#micPublication = null;
      await this.#unpublish(publication);
      return;
    }

    if (this.#micPublication?.track) {
      if (this.#micPublication.track.mediaStreamTrack !== track) {
        await this.#micPublication.track.replaceTrack(track);
      }
      return;
    }

    await this.#publishMicrophone();
  }

  // The SFU doesn't consult the plugin's roster, so a participant expelled
  // from it can still hold live subscriptions; drop them explicitly.
  dropParticipant(userId) {
    const identities = [
      this.#agentIdentities.get(userId) ?? String(userId),
      ...(Number(userId) > 0 ? [`obs:${userId}`] : []),
    ];

    for (const identity of identities) {
      const participant = this.#room?.remoteParticipants?.get(identity);
      participant?.trackPublications?.forEach((publication) => {
        try {
          publication.setSubscribed(false);
        } catch {
          // Already unsubscribed or tearing down.
        }
      });
    }
  }

  restoreParticipant(userId) {
    const participant = this.#room?.remoteParticipants?.get(
      this.#agentIdentities.get(userId) ?? String(userId)
    );
    participant?.trackPublications?.forEach((publication) => {
      if (this.#isWatchGatedPublication(publication, participant)) {
        this.#applyDesiredSubscription(publication, participant);
      } else {
        try {
          publication.setSubscribed(true);
        } catch {
          // The publication is tearing down.
        }
      }
      if (
        !publication.track ||
        (this.#isWatchGatedPublication(publication, participant) &&
          !this.#watchingVideo)
      ) {
        return;
      }
      const track = publication.track;
      const streams =
        publication.source === this.#sdk.Track.Source.ScreenShareAudio
          ? []
          : [track.mediaStream ?? new MediaStream()];
      const options =
        track.kind === "video"
          ? {
              mediaKind:
                publication.source === this.#sdk.Track.Source.ScreenShare
                  ? "screen"
                  : "camera",
            }
          : undefined;
      this.#onTrack(
        this.#roomId,
        userId,
        track.mediaStreamTrack,
        streams,
        track.receiver,
        options
      );
    });
  }

  syncAgentIdentities(participants) {
    const next = new Map(
      participants
        .filter(
          (participant) => participant.id < 0 && participant.livekit_identity
        )
        .map((participant) => [
          Number(participant.id),
          participant.livekit_identity,
        ])
    );
    for (const [userId, identity] of this.#agentIdentities) {
      if (next.get(userId) !== identity) {
        this.dropParticipant(userId);
        this.#onParticipantGone(this.#roomId, userId);
      }
    }
    this.#agentIdentities = next;
  }

  // Terminal-disconnect recovery: up to three attempts, each awaiting a
  // freshly minted token (the old one is likely past its 10-minute TTL).
  // Resolves "reconnected", "gone" (server says the room instance ended),
  // "aborted" (session torn down mid-ladder), or "failed" (exhausted).
  async reconnectWithToken() {
    if (this.#reconnecting) {
      return "failed";
    }
    this.#reconnecting = true;

    try {
      for (const delayMs of reconnectDelaysMs) {
        if (delayMs > 0) {
          await wait(delayMs);
        }
        if (this.#closed) {
          return "aborted";
        }

        let minted;
        try {
          minted = await this.#mintToken();
        } catch (error) {
          if ((error?.jqXHR?.status ?? error?.status) === 410) {
            return "gone";
          }
          continue;
        }

        if (this.#closed) {
          return "aborted";
        }

        try {
          await this.connect(minted.url, minted.token);
          return this.#closed ? "aborted" : "reconnected";
        } catch (error) {
          liveLog.warn(
            `[live-livekit] reconnect attempt failed for room ${this.#roomId}`,
            error
          );
        }
      }

      return this.#closed ? "aborted" : "failed";
    } finally {
      this.#reconnecting = false;
    }
  }

  // Effective tiers already clamped by the service (user choice vs room and
  // site caps). Read at publish time, so a changed preference applies on the
  // next publish without renegotiating current ones.
  #qualityTiers() {
    return this.#getQualityTiers?.() ?? {};
  }

  async #syncCameraPublication(track) {
    if (this.#cameraPublication && !track) {
      const publication = this.#cameraPublication;
      this.#cameraPublication = null;
      await this.#unpublish(publication);
      return;
    }

    if (!track) {
      return;
    }

    if (this.#cameraPublication?.track) {
      // Same kind, new track: device switch or blur pipeline swap.
      if (this.#cameraPublication.track.mediaStreamTrack !== track) {
        await this.#cameraPublication.track.replaceTrack(track);
      }
      return;
    }

    const { Track } = this.#sdk;
    const tiers = this.#qualityTiers();
    const encoding = cameraEncodingFor(tiers.camera);
    const livekitEncoding = {
      maxBitrate: encoding.maxBitrate,
      maxFramerate: encoding.maxFramerate,
    };

    try {
      this.#cameraPublication = await this.#room.localParticipant.publishTrack(
        track,
        {
          source: Track.Source.Camera,
          simulcast: true,
          videoEncoding: livekitEncoding,
          videoSimulcastLayers: this.#cameraSimulcastLayers(
            track,
            tiers.camera
          ),
        }
      );
    } catch (error) {
      liveLog.warn(
        `[live-livekit] failed to publish camera video for room ${this.#roomId}`,
        error
      );
    }
  }

  async #syncScreenVideoPublication(track) {
    if (this.#screenVideoPublication && !track) {
      const publication = this.#screenVideoPublication;
      this.#screenVideoPublication = null;
      await this.#unpublish(publication);
      return;
    }

    if (!track) {
      return;
    }

    if (this.#screenVideoPublication?.track) {
      if (this.#screenVideoPublication.track.mediaStreamTrack !== track) {
        await this.#screenVideoPublication.track.replaceTrack(track);
      }
      return;
    }

    const { Track } = this.#sdk;
    const tiers = this.#qualityTiers();
    const encoding = screenEncodingFor(tiers.screen);
    const livekitEncoding = {
      maxBitrate: encoding.maxBitrate,
      maxFramerate: encoding.maxFramerate,
    };

    try {
      this.#screenVideoPublication =
        await this.#room.localParticipant.publishTrack(track, {
          source: Track.Source.ScreenShare,
          simulcast: true,
          screenShareEncoding: livekitEncoding,
        });
    } catch (error) {
      liveLog.warn(
        `[live-livekit] failed to publish screen video for room ${this.#roomId}`,
        error
      );
    }
  }

  // Without explicit layers the SDK falls back to its 180p/360p presets with
  // low bitrate caps, which is what most subscribers would end up watching.
  // Lower layers mirror the mesh ladder's lower rungs instead.
  #cameraSimulcastLayers(track, tier) {
    const settings = track.getSettings?.() ?? {};
    const width = settings.width || DEFAULT_CAMERA_DIMENSIONS.width;
    const height = settings.height || DEFAULT_CAMERA_DIMENSIONS.height;

    return cameraSimulcastLayersFor(tier).map(
      (layer) =>
        new this.#sdk.VideoPreset(
          Math.round(width / layer.scaleResolutionDownBy),
          Math.round(height / layer.scaleResolutionDownBy),
          layer.maxBitrate,
          layer.maxFramerate
        )
    );
  }

  async #syncScreenAudioPublication(track) {
    const current = this.#screenAudioPublication;
    if (current && current.track?.mediaStreamTrack !== track) {
      this.#screenAudioPublication = null;
      await this.#unpublish(current);
    }

    if (!track || this.#screenAudioPublication) {
      return;
    }

    try {
      this.#screenAudioPublication =
        await this.#room.localParticipant.publishTrack(track, {
          source: this.#sdk.Track.Source.ScreenShareAudio,
          // DTX is tuned for speech pauses and would gate content audio.
          dtx: false,
          audioBitrate: SCREEN_AUDIO_BITRATE,
        });
    } catch (error) {
      liveLog.warn(
        `[live-livekit] failed to publish screen audio for room ${this.#roomId}`,
        error
      );
    }
  }

  async #unpublish(publication) {
    if (!publication?.track || !this.#room) {
      return;
    }

    try {
      // The service owns capture-track lifecycle; never stop on unpublish
      // (a blur pipeline may still be feeding the track).
      await this.#room.localParticipant.unpublishTrack(
        publication.track,
        false
      );
    } catch (error) {
      liveLog.warn(
        `[live-livekit] failed to unpublish a track for room ${this.#roomId}`,
        error
      );
    }
  }

  #isWatchGatedSource(source) {
    const { Track } = this.#sdk;
    return (
      source === Track.Source.Camera ||
      source === Track.Source.ScreenShare ||
      source === Track.Source.ScreenShareAudio
    );
  }

  #isWatchGatedPublication(publication, participant) {
    if (this.#parseParticipant(participant)?.isObs) {
      return true;
    }
    return this.#isWatchGatedSource(publication?.source);
  }

  #isAudioPublication(publication) {
    const { Track } = this.#sdk;
    return (
      publication?.kind === "audio" ||
      publication?.source === Track.Source.Microphone ||
      publication?.source === Track.Source.ScreenShareAudio
    );
  }

  #applyDesiredSubscription(publication, participant) {
    const parsed = this.#parseParticipant(participant);
    if (parsed?.isSelfObs) {
      // Never subscribe to our own OBS audio to prevent echo/feedback.
      try {
        publication.setSubscribed(
          this.#isAudioPublication(publication) ? false : this.#watchingVideo
        );
      } catch {
        // The publication is tearing down; nothing to gate.
      }
      return;
    }

    if (!this.#isWatchGatedPublication(publication, participant)) {
      return;
    }

    try {
      publication.setSubscribed(this.#watchingVideo);
    } catch {
      // The publication is tearing down; nothing to gate.
    }
  }

  // With adaptiveStream off the SDK would leave every subscription on the
  // HIGH simulcast layer, regressing downlink vs the mesh ladder in big
  // rooms; pick layers explicitly instead, stepping down where the mesh
  // ladder does.
  #applySubscriberQuality(publication, participant) {
    const { Track, VideoQuality } = this.#sdk;
    const isObs = !!this.#parseParticipant(participant)?.isObs;

    let quality;
    if (isObs || publication?.source === Track.Source.ScreenShare) {
      quality = VideoQuality.HIGH;
    } else if (publication?.source === Track.Source.Camera) {
      const publisherCount = this.#getVideoPublisherCount?.() ?? 0;
      if (publisherCount > LOW_LAYER_PUBLISHER_THRESHOLD) {
        quality = VideoQuality.LOW;
      } else if (publisherCount > MEDIUM_LAYER_PUBLISHER_THRESHOLD) {
        quality = VideoQuality.MEDIUM;
      } else {
        quality = VideoQuality.HIGH;
      }
    } else {
      return;
    }

    try {
      publication.setVideoQuality(quality);
    } catch {
      // The publication is tearing down; the next subscription re-applies.
    }
  }

  #parseParticipant(participant) {
    const identity = String(participant?.identity ?? "");
    const obsMatch = OBS_IDENTITY_PATTERN.exec(identity);
    if (obsMatch) {
      const userId = Number(obsMatch[1]);
      if (!Number.isSafeInteger(userId)) {
        return null;
      }
      return {
        userId,
        isObs: true,
        isSelfObs: userId === this.#currentUserId,
      };
    }

    for (const [botId, agentIdentity] of this.#agentIdentities) {
      if (identity === agentIdentity) {
        return { userId: botId, isObs: false, isSelfObs: false };
      }
    }
    const userId = Number(identity);
    if (!/^-?[1-9]\d*$/.test(identity) || !Number.isSafeInteger(userId)) {
      return null;
    }
    if (this.#agentIdentities.has(userId) || userId === this.#currentUserId) {
      return null;
    }
    return { userId, isObs: false, isSelfObs: false };
  }

  #obsHasSubscribedVideo(participant) {
    let hasVideo = false;
    participant?.trackPublications?.forEach((publication) => {
      if (publication?.isSubscribed && publication?.kind === "video") {
        hasVideo = true;
      }
    });
    return hasVideo;
  }

  #wireRoomEvents(room) {
    const { RoomEvent, Track, DisconnectReason } = this.#sdk;

    if (RoomEvent.ParticipantConnected) {
      room.on(RoomEvent.ParticipantConnected, (participant) => {
        if (this.#parseParticipant(participant)?.isSelfObs) {
          this.#onSelfObsStateChange(this.#roomId, true);
        }
      });
    }

    room.on(RoomEvent.TrackSubscribed, (track, publication, participant) => {
      const parsed = this.#parseParticipant(participant);
      if (!parsed) {
        return;
      }

      if (parsed.isSelfObs) {
        this.#onSelfObsStateChange(this.#roomId, true);
        if (track.kind === "audio") {
          try {
            publication.setSubscribed(false);
          } catch {
            // Already unsubscribed or tearing down.
          }
          return;
        }
        if (!this.#watchingVideo) {
          this.#applyDesiredSubscription(publication, participant);
          return;
        }
        this.#applySubscriberQuality(publication, participant);
        this.#onLocalObsVideoTrack(this.#roomId, track.mediaStreamTrack);
        return;
      }

      // Auto-subscribe can deliver watch-gated media before the gate applies
      // (publications that already existed when the room connected); drop the
      // subscription instead of registering a soundtrack or video nobody is
      // watching.
      if (
        this.#isWatchGatedPublication(publication, participant) &&
        !this.#watchingVideo
      ) {
        this.#applyDesiredSubscription(publication, participant);
        return;
      }

      if (track.kind === "video") {
        this.#applySubscriberQuality(publication, participant);
      }

      // A bare audio track (empty streams argument) is how screen audio is
      // told apart from mic audio in #registerRemoteTrack; every other kind
      // must arrive with a stream attached. OBS audio is always screen audio
      // regardless of the source label WHIP passthrough assigns.
      const isScreenAudio =
        publication?.source === Track.Source.ScreenShareAudio ||
        (parsed.isObs && track.kind === "audio");
      const streams = isScreenAudio
        ? []
        : [track.mediaStream ?? new MediaStream()];

      const trackOptions = {};
      if (parsed.isObs) {
        trackOptions.owner = "obs";
      }
      if (track.kind === "video") {
        trackOptions.mediaKind =
          parsed.isObs || publication?.source === Track.Source.ScreenShare
            ? "screen"
            : "camera";
      }

      this.#onTrack(
        this.#roomId,
        parsed.userId,
        track.mediaStreamTrack,
        streams,
        track.receiver,
        Object.keys(trackOptions).length ? trackOptions : undefined
      );
    });

    room.on(RoomEvent.TrackPublished, (publication, participant) => {
      if (this.#parseParticipant(participant)?.isSelfObs) {
        this.#onSelfObsStateChange(this.#roomId, true);
      }
      // A camera, screen, or OBS track published while this client isn't
      // watching must start unsubscribed; auto-subscribe only covers what
      // existed at connect time.
      this.#applyDesiredSubscription(publication, participant);
    });

    room.on(RoomEvent.ParticipantPermissionsChanged, (_prev, participant) => {
      if (participant !== room.localParticipant) {
        return;
      }

      // A server-side permission update (e.g. a promotion synced by the
      // backend) lets the mic publish without a reconnect.
      this.refreshPublications().catch((error) => {
        liveLog.warn(
          `[live-livekit] failed to refresh publications for room ${this.#roomId}`,
          error
        );
      });
    });

    room.on(RoomEvent.TrackUnsubscribed, (track, publication, participant) => {
      const parsed = this.#parseParticipant(participant);
      if (!parsed) {
        return;
      }

      if (parsed.isSelfObs) {
        if (track?.kind === "video") {
          this.#onLocalObsVideoTrack(this.#roomId, null);
        }
        return;
      }

      if (parsed.isObs) {
        const keepVideo =
          track?.kind === "audio" && this.#obsHasSubscribedVideo(participant);
        this.#onParticipantMediaGone(this.#roomId, parsed.userId, {
          keepVideo,
          owner: "obs",
        });
        return;
      }

      // Losing the microphone (server-side unpublish, e.g. a permission
      // revocation) drops the participant's media entry; it is rebuilt from
      // scratch if the mic is ever re-subscribed. Non-mic tracks are removed
      // individually so stopping a screen share leaves the camera (and mic)
      // untouched, and vice versa.
      if (publication?.source === Track.Source.Microphone) {
        this.#onParticipantGone(this.#roomId, parsed.userId);
      } else if (publication?.source === Track.Source.ScreenShare) {
        this.#onParticipantMediaGone(this.#roomId, parsed.userId, {
          keepCamera: true,
          keepScreenAudio: true,
        });
      } else if (publication?.source === Track.Source.ScreenShareAudio) {
        this.#onParticipantMediaGone(this.#roomId, parsed.userId, {
          keepCamera: true,
          keepScreenVideo: true,
        });
      } else if (publication?.source === Track.Source.Camera) {
        this.#onParticipantMediaGone(this.#roomId, parsed.userId, {
          keepScreenVideo: true,
          keepScreenAudio: true,
        });
      }
    });

    room.on(RoomEvent.ParticipantDisconnected, (participant) => {
      const parsed = this.#parseParticipant(participant);
      if (!parsed) {
        return;
      }

      if (parsed.isSelfObs) {
        this.#onLocalObsVideoTrack(this.#roomId, null);
        this.#onSelfObsStateChange(this.#roomId, false);
        return;
      }

      if (parsed.isObs) {
        this.#onParticipantMediaGone(this.#roomId, parsed.userId, {
          owner: "obs",
        });
        return;
      }

      this.#onParticipantGone(this.#roomId, parsed.userId);
    });

    room.on(RoomEvent.Disconnected, (reason) => {
      if (room !== this.#room || this.#closed) {
        return;
      }

      this.#room = null;
      this.#micPublication = null;
      this.#cameraPublication = null;
      this.#screenVideoPublication = null;
      this.#screenAudioPublication = null;

      if (reason === DisconnectReason.CLIENT_INITIATED) {
        return;
      }

      const kind =
        reason === DisconnectReason.DUPLICATE_IDENTITY
          ? "duplicate_identity"
          : "terminal";
      this.#onDisconnected(kind, DisconnectReason[reason] ?? String(reason));
    });

    room.on(RoomEvent.Reconnecting, () => {
      liveLog.info(
        `[live-livekit] connection interrupted for room ${this.#roomId}; SDK is resuming`
      );
      this.#onConnectionChange("reconnecting");
    });

    room.on(RoomEvent.Reconnected, () => {
      liveLog.info(
        `[live-livekit] connection resumed for room ${this.#roomId}`
      );
      this.#onConnectionChange("connected");
    });
  }

  async #publishMicrophone() {
    const track = this.#getLocalStream?.()?.getAudioTracks?.()?.[0];
    if (!track || !this.#room) {
      return;
    }

    try {
      // The pipeline's processed tracks publish as-is; mute/PTT keep
      // flipping track.enabled, so the SFU carries DTX-suppressed silence
      // instead of a mute/unmute renegotiation.
      const micOptions = {
        source: this.#sdk.Track.Source.Microphone,
        dtx: true,
        red: true,
      };
      const voiceBitrate = voiceBitrateFor(this.#qualityTiers().live);
      if (voiceBitrate) {
        micOptions.audioBitrate = voiceBitrate;
      }
      this.#micPublication = await this.#room.localParticipant.publishTrack(
        track,
        micOptions
      );
    } catch (error) {
      // A rejected publish (e.g. a stale token after a role change) must
      // not fail the join — the user can still listen.

      liveLog.warn(
        `[live-livekit] failed to publish microphone for room ${this.#roomId}`,
        error
      );
    }
  }
}
