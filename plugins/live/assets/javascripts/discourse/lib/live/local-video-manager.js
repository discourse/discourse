import { tracked } from "@glimmer/tracking";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import liveLog from "discourse/plugins/live/discourse/lib/live/logger";
import BackgroundBlurManager from "./background-blur.js";
import {
  cameraConstraints,
  preferredVideoInputDeviceId,
  setPreferredVideoInputDeviceId,
} from "./media-devices.js";
import { activeLiveVideoProcessor } from "./media-processors.js";
import PeerManager from "./peer-manager.js";
import { SCREEN_CONTENT_MOTION } from "./quality-preferences.js";
import {
  applyScreenAudioQuality,
  applyVideoQuality,
  screenCaptureFramerate,
} from "./video-quality.js";

const BUILTIN_BLUR_ID = "background-blur";

// Owns the local video pipeline: camera/screen capture, optional video effects
// (built-in background blur or registered external processors), device
// switching, per-peer sender sync and the is_video_on/is_screen_sharing state
// broadcast.
export default class LocalVideoManager {
  @tracked stream = null;
  @tracked kind = null;
  @tracked blurEnabled = BackgroundBlurManager.isPreferred();
  @tracked blurAmount = BackgroundBlurManager.storedAmount();
  @tracked inputDeviceId = preferredVideoInputDeviceId();
  @tracked activeProcessorId = null;

  #rawStream = null;
  #activeProcessor = null;

  // All async mutations of the video pipeline (blur toggle, device switch)
  // run through this queue so they can't interleave, and each op validates
  // the epoch after every await so a camera stop/restart during the await
  // (which can take seconds on first model load) is detected instead of
  // resurrecting streams that were already stopped.
  #queue = Promise.resolve();
  #epoch = 0;

  #peerManager;
  #getParticipantSessionId;
  #getLivekitSession;
  #isMeshRoom;
  #isActiveRoom;
  #isConnectingRoom;
  #getFirstActiveRoomId;
  #getActiveRoomId;
  #getRoom;
  #canPublish;
  #getCameraQuality;
  #getScreenQuality;
  #getScreenContent;
  #isBlurAllowed;
  #setParticipantVideoState;
  #showError;
  #onScreenShareEnded;

  constructor(options) {
    this.#peerManager = options.peerManager;
    this.#getParticipantSessionId =
      options.getParticipantSessionId ?? (() => undefined);
    this.#getLivekitSession = options.getLivekitSession;
    this.#isMeshRoom = options.isMeshRoom;
    this.#isActiveRoom = options.isActiveRoom;
    this.#isConnectingRoom = options.isConnectingRoom;
    this.#getFirstActiveRoomId = options.getFirstActiveRoomId;
    this.#getActiveRoomId = options.getActiveRoomId;
    this.#getRoom = options.getRoom;
    this.#canPublish = options.canPublish;
    this.#getCameraQuality = options.getCameraQuality;
    this.#getScreenQuality = options.getScreenQuality;
    this.#getScreenContent = options.getScreenContent;
    this.#isBlurAllowed = options.isBlurAllowed;
    this.#setParticipantVideoState = options.setParticipantVideoState;
    this.#showError = options.showError;
    this.#onScreenShareEnded = options.onScreenShareEnded;
  }

  get blurSupported() {
    return BackgroundBlurManager.isSupported();
  }

  get track() {
    return this.stream?.getVideoTracks()?.[0] || null;
  }

  get screenAudioTrack() {
    if (this.kind !== "screen") {
      return null;
    }
    return this.stream?.getAudioTracks()?.[0] || null;
  }

  trackFor(roomId, remoteUserId) {
    const track = this.track;
    if (!track) {
      return null;
    }

    if (!this.#isActiveRoom(roomId) && !this.#isConnectingRoom(roomId)) {
      return null;
    }

    const room = this.#getRoom(roomId);
    const participant = (room?.active_participants || []).find(
      (entry) => Number(entry?.id) === Number(remoteUserId)
    );

    return participant?.watching_video ? track : null;
  }

  screenAudioTrackFor(roomId, remoteUserId) {
    if (!this.screenAudioTrack) {
      return null;
    }
    return this.trackFor(roomId, remoteUserId) ? this.screenAudioTrack : null;
  }

  destroy() {
    this.stream?.getTracks().forEach((track) => track.stop());
    this.stream = null;
    this.kind = null;
    this.#teardownEffects();
  }

  async toggleCamera() {
    if (this.kind === "camera") {
      await this.stop();
      return;
    }

    await this.start("camera");
  }

  async toggleScreenShare() {
    if (this.kind === "screen") {
      await this.stop();
      return;
    }

    await this.start("screen");
  }

  toggleBlur() {
    return this.#enqueueOp(() => this.#toggleBlurOp());
  }

  reconcileEffects() {
    return this.#enqueueOp(() => this.#reconcileEffectsOp());
  }

  setBlurAmount(value) {
    const clamped = Math.max(0, Math.min(100, Math.round(value)));
    this.blurAmount = clamped;
    BackgroundBlurManager.storeAmount(clamped);
    if (this.activeProcessorId === BUILTIN_BLUR_ID) {
      this.#activeProcessor?.setAmount?.(clamped);
    }
  }

  setInputDevice(deviceId) {
    return this.#enqueueOp(() => this.#setInputDeviceOp(deviceId));
  }

  async start(kind, { shouldContinue, silent = false } = {}) {
    const roomId = this.#getFirstActiveRoomId();
    if (!roomId) {
      return;
    }

    if (!this.#canPublish(kind, roomId)) {
      if (!silent) {
        this.#showError("live.video.publisher_limit");
      }
      return;
    }

    // Capture must be the first await: Firefox only allows getDisplayMedia
    // while the click's transient activation is alive, and awaiting anything
    // else first (e.g. stopping the current camera) consumes it. The old
    // stream is torn down after the picker succeeds, which also keeps the
    // camera running when the user cancels the picker.
    let stream;
    try {
      if (kind === "screen") {
        // Tab/system audio rides along for watch-along use. Voice processing
        // is disabled because it is tuned for speech and mangles content
        // audio; browsers without display-audio support just return no audio
        // track. The user can still untick audio in the picker.
        stream = await navigator.mediaDevices.getDisplayMedia({
          video: {
            frameRate: {
              max: screenCaptureFramerate(this.#getScreenQuality(roomId)),
            },
          },
          audio: {
            echoCancellation: false,
            noiseSuppression: false,
            autoGainControl: false,
          },
          systemAudio: "include",
        });
      } else {
        stream = await navigator.mediaDevices.getUserMedia({
          video: cameraConstraints(
            this.inputDeviceId,
            this.#getCameraQuality(roomId)
          ),
        });
      }
    } catch (error) {
      liveLog.warn(`[live] failed to obtain ${kind} stream`);
      if (
        !silent &&
        error?.name !== "NotAllowedError" &&
        error?.name !== "AbortError"
      ) {
        this.#showError("live.video.capture_failed");
      }
      return;
    }

    // The user may have left the room while the capture picker was open.
    if (!this.#isActiveRoom(roomId) || (shouldContinue && !shouldContinue())) {
      stream.getTracks().forEach((streamTrack) => streamTrack.stop());
      return;
    }

    if (this.kind) {
      await this.stop({ broadcast: false });
    }

    const track = stream.getVideoTracks()[0];
    if (!track) {
      stream.getTracks().forEach((streamTrack) => streamTrack.stop());
      return;
    }

    // Steers the encoder's sharpness/smoothness trade-off; the matching
    // degradationPreference is applied per-sender in applyVideoQuality.
    if (kind === "screen" && "contentHint" in track) {
      track.contentHint =
        this.#getScreenContent() === SCREEN_CONTENT_MOTION
          ? "motion"
          : "detail";
    }

    const epoch = ++this.#epoch;

    track.contentHint = kind === "screen" ? "detail" : "motion";
    track.addEventListener("ended", () => this.#handleTrackEnded(epoch, kind), {
      once: true,
    });

    const audioTrack =
      kind === "screen" ? stream.getAudioTracks()[0] : undefined;
    if (audioTrack) {
      audioTrack.contentHint = "music";
    }

    let outgoingStream = stream;
    if (kind === "camera") {
      const effect = await this.#startEffect(
        stream,
        () =>
          epoch === this.#epoch &&
          this.#isActiveRoom(roomId) &&
          (!shouldContinue || shouldContinue()),
        { silent }
      );

      if (!effect) {
        stream.getTracks().forEach((streamTrack) => streamTrack.stop());
        return;
      }

      if (effect.manager) {
        this.#activeProcessor = effect.manager;
        this.activeProcessorId = effect.id;
        this.#rawStream = stream;
        outgoingStream = effect.processed;
      }
    }

    this.stream = outgoingStream;
    this.kind = kind;

    try {
      await this.#broadcastState(roomId);
    } catch (error) {
      await this.stop({ broadcast: false });
      if (!silent) {
        popupAjaxError(error);
      }
      return;
    }

    if (!this.#ownsPipeline(epoch, outgoingStream, kind)) {
      return;
    }
    if (shouldContinue && !shouldContinue()) {
      await this.stop();
      return;
    }

    await this.syncSenders(roomId);

    if (!this.#ownsPipeline(epoch, outgoingStream, kind)) {
      return;
    }
    if (shouldContinue && !shouldContinue()) {
      await this.stop();
      return;
    }

    // Applies any effect preference change that raced this startup (e.g. a
    // toggle was flipped while the model loaded for the initial wrap).
    this.#enqueueOp(() => this.#reconcileEffectsOp());
  }

  async stop({ broadcast = true } = {}) {
    // Invalidates any queued pipeline op that is mid-await on this session.
    this.#epoch++;

    const roomId = this.#getFirstActiveRoomId();
    const stream = this.stream;

    this.stream = null;
    this.kind = null;

    stream?.getTracks().forEach((track) => track.stop());
    this.#teardownEffects();

    if (roomId) {
      await this.syncSenders(roomId);
      if (broadcast) {
        await this.#broadcastState(roomId).catch(() => {});
      }
    }
  }

  // Live re-apply after a preference change: encoder ceilings are cheap
  // (setParameters, no renegotiation) and camera capture follows via
  // applyConstraints. Screen capture framerate and LiveKit publish options
  // are fixed at capture/publish time and pick up the change on the next
  // share or join.
  async refreshQuality({ contentHintChanged = false } = {}) {
    if (contentHintChanged) {
      this.#applyContentHint();
    }

    const roomId = this.#getActiveRoomId();
    if (!roomId || !this.kind) {
      return;
    }

    if (this.kind === "camera") {
      const track =
        this.#rawStream?.getVideoTracks?.()?.[0] ??
        this.stream?.getVideoTracks?.()?.[0];
      if (track) {
        try {
          await track.applyConstraints(
            cameraConstraints(
              this.inputDeviceId,
              this.#getCameraQuality(roomId)
            )
          );
        } catch {
          liveLog.warn("[live] failed to re-apply camera constraints");
        }
      }
    }

    await this.#applyQuality(roomId);
  }

  // Each peer has a dedicated sender, so video is only attached toward peers
  // currently watching the room page — every skipped peer saves an entire
  // encoder session, not just bandwidth.
  async syncSenders(roomId) {
    if (!this.#isMeshRoom(roomId)) {
      // The SFU is published to once regardless of watchers; per-watcher
      // receive gating happens on the subscriber side instead
      // (setVideoSubscriptionsEnabled).
      await this.#getLivekitSession(roomId)?.syncLocalVideo(
        this.track,
        this.screenAudioTrack,
        this.kind
      );
      return;
    }

    const peers = this.#peerManager.getRoomPeers(roomId);
    if (!peers) {
      return;
    }

    for (const [remoteUserId, pc] of peers) {
      const desired = this.trackFor(roomId, remoteUserId);

      const transceiver = PeerManager.videoTransceiverFor(pc);
      if (transceiver && transceiver.sender.track !== desired) {
        try {
          await transceiver.sender.replaceTrack(desired);
        } catch {
          liveLog.warn("[live] failed to sync video sender for peer");
        }
      }

      // Screen audio follows the same watching gate as the video track, so
      // non-watchers don't get a soundtrack without a picture.
      const desiredAudio = desired ? this.screenAudioTrack : null;
      const audioTransceiver = PeerManager.screenAudioTransceiverFor(pc);
      if (audioTransceiver && audioTransceiver.sender.track !== desiredAudio) {
        try {
          await audioTransceiver.sender.replaceTrack(desiredAudio);
          if (desiredAudio) {
            await applyScreenAudioQuality(audioTransceiver.sender);
          }
        } catch {
          liveLog.warn("[live] failed to sync screen audio sender for peer");
        }
      }
    }

    await this.#applyQuality(roomId);
  }

  #enqueueOp(operation) {
    const run = this.#queue.then(operation, operation);
    this.#queue = run.catch(() => {});
    return run;
  }

  async #toggleBlurOp() {
    const enabled = !this.blurEnabled;
    this.blurEnabled = enabled;
    BackgroundBlurManager.setPreference(enabled);
    await this.#reconcileEffectsOp();
  }

  #resolveDesiredProcessor() {
    const external = activeLiveVideoProcessor();
    if (external) {
      return { id: external.id, external };
    }
    if (this.blurEnabled && this.#isBlurAllowed() && this.blurSupported) {
      return { id: BUILTIN_BLUR_ID, external: null };
    }
    return null;
  }

  // Brings the pipeline in line with the active video effect preference:
  // wraps, swaps, or unwraps the published camera stream. A no-op when the
  // camera is off (the preference simply applies at the next camera start) or
  // when the pipeline already matches.
  async #reconcileEffectsOp() {
    if (this.kind !== "camera") {
      return;
    }

    const desired = this.#resolveDesiredProcessor();
    const desiredId = desired?.id ?? null;

    if (desiredId === this.activeProcessorId) {
      return;
    }

    const raw = this.#rawStream ?? this.stream;
    if (!raw) {
      return;
    }

    if (desired) {
      const epoch = this.#epoch;
      const previousStream = this.stream;
      const result = await this.#createProcessor(desired, raw);

      // The camera may have been stopped or replaced while the processor loaded.
      if (
        epoch !== this.#epoch ||
        (this.#rawStream ?? this.stream) !== raw ||
        this.stream !== previousStream
      ) {
        result?.manager?.teardown();
        return;
      }

      if (!result.manager) {
        this.#handleProcessorFailure(desired, result.error);
        // The failed processor may have reverted its own preference; re-check
        // whether we should fall back to another effect or raw stream.
        const fallback = this.#resolveDesiredProcessor();
        if (
          (fallback?.id ?? null) !== this.activeProcessorId &&
          fallback?.id !== desired.id
        ) {
          await this.#reconcileEffectsOp();
        }
        return;
      }

      const currentDesired = this.#resolveDesiredProcessor();
      if (currentDesired?.id !== desired.id) {
        result.manager.teardown();
        await this.#reconcileEffectsOp();
        return;
      }

      this.#activeProcessor?.teardown();
      this.#activeProcessor = result.manager;
      this.activeProcessorId = desired.id;
      this.#rawStream = raw;
      this.stream = result.processed;
    } else {
      this.stream = raw;
      this.#teardownEffects();
    }

    const roomId = this.#getFirstActiveRoomId();
    if (roomId) {
      await this.syncSenders(roomId);
    }
  }

  #revertBlurPreference({ silent = false } = {}) {
    this.blurEnabled = false;
    BackgroundBlurManager.setPreference(false);
    if (!silent) {
      this.#showError("live.video_settings.blur_failed");
    }
  }

  async #setInputDeviceOp(deviceId) {
    const previousDeviceId = this.inputDeviceId;
    this.inputDeviceId = deviceId;

    if (this.kind !== "camera") {
      setPreferredVideoInputDeviceId(deviceId);
      return true;
    }

    const epoch = this.#epoch;
    const constraints = {
      video: cameraConstraints(deviceId, this.#getCameraQuality(), {
        exact: true,
      }),
    };

    let newStream;
    try {
      newStream = await navigator.mediaDevices.getUserMedia(constraints);
    } catch (error) {
      if (!this.#cameraBusyError(error)) {
        liveLog.warn("[live] failed to switch camera");
        this.inputDeviceId = previousDeviceId;
        this.#showSwitchError(error);
        return false;
      }

      if (epoch !== this.#epoch || this.kind !== "camera") {
        setPreferredVideoInputDeviceId(deviceId);
        return true;
      }

      // Phones expose a single camera pipeline: the next device can't open
      // while the current one is still capturing, so release ours and retry.
      this.#stopCurrentCapture();

      try {
        newStream = await navigator.mediaDevices.getUserMedia(constraints);
      } catch (retryError) {
        return this.#rollbackSwitch(previousDeviceId, epoch, retryError);
      }
    }

    setPreferredVideoInputDeviceId(deviceId);
    return this.#swapCameraStream(newStream, epoch);
  }

  // Failure modes for busy hardware, as opposed to a denied permission or a
  // missing device.
  #cameraBusyError(error) {
    return error?.name === "NotReadableError" || error?.name === "AbortError";
  }

  #stopCurrentCapture() {
    const capture = this.#rawStream ?? this.stream;
    capture?.getVideoTracks().forEach((track) => track.stop());
  }

  #showSwitchError(error) {
    this.#showError(
      error?.name === "NotAllowedError"
        ? "live.video.camera_switch_denied"
        : "live.video.camera_switch_failed"
    );
  }

  // The old capture was already released for the retry, so a failed switch
  // can't silently keep the previous stream: reacquire it, and if even that
  // fails treat the camera as gone.
  async #rollbackSwitch(previousDeviceId, epoch, error) {
    liveLog.warn("[live] failed to switch camera");
    this.inputDeviceId = previousDeviceId;

    if (epoch === this.#epoch && this.kind === "camera") {
      let previousStream;
      try {
        previousStream = await navigator.mediaDevices.getUserMedia({
          video: cameraConstraints(previousDeviceId, this.#getCameraQuality()),
        });
      } catch {
        await this.stop();
      }

      if (previousStream) {
        await this.#swapCameraStream(previousStream, epoch);
      }
    }

    this.#showSwitchError(error);
    return false;
  }

  async #swapCameraStream(newStream, epoch) {
    const track = newStream.getVideoTracks()[0];

    // The camera may have been stopped while the new capture started; the
    // preference is kept but nothing is swapped.
    if (epoch !== this.#epoch || this.kind !== "camera") {
      newStream.getTracks().forEach((streamTrack) => streamTrack.stop());
      return true;
    }

    if (!track) {
      newStream.getTracks().forEach((streamTrack) => streamTrack.stop());
      return false;
    }

    track.contentHint = "motion";

    const oldStream = this.stream;
    const oldRaw = this.#rawStream;

    const effect = await this.#startEffect(
      newStream,
      () =>
        epoch === this.#epoch &&
        this.kind === "camera" &&
        this.stream === oldStream
    );

    if (!effect) {
      newStream.getTracks().forEach((streamTrack) => streamTrack.stop());
      return true;
    }

    this.#activeProcessor?.teardown();
    this.#activeProcessor = effect.manager;
    this.activeProcessorId = effect.id;
    this.#rawStream = effect.manager ? newStream : null;
    this.stream = effect.processed ?? newStream;

    const swappedEpoch = ++this.#epoch;
    track.addEventListener(
      "ended",
      () => this.#handleTrackEnded(swappedEpoch, "camera"),
      { once: true }
    );

    oldStream?.getTracks().forEach((streamTrack) => streamTrack.stop());
    if (oldRaw && oldRaw !== oldStream) {
      oldRaw.getTracks().forEach((streamTrack) => streamTrack.stop());
    }

    const roomId = this.#getFirstActiveRoomId();
    if (roomId) {
      await this.syncSenders(roomId);
    }

    return true;
  }

  // Starts the effect the preferences resolve to. A failed external
  // processor's onFailure may disable it and uncover a lower-priority effect,
  // so preferences are resolved again until one starts or nothing new is
  // left. Returns null when `isCurrent` says the pipeline moved on mid-setup.
  async #startEffect(stream, isCurrent, { silent = false } = {}) {
    const attempted = new Set();
    let desired = this.#resolveDesiredProcessor();

    while (desired && !attempted.has(desired.id)) {
      attempted.add(desired.id);
      const result = await this.#createProcessor(desired, stream);

      if (!isCurrent()) {
        result.manager?.teardown();
        return null;
      }

      if (result.manager) {
        return {
          id: desired.id,
          manager: result.manager,
          processed: result.processed,
        };
      }

      this.#handleProcessorFailure(desired, result.error, { silent });
      desired = this.#resolveDesiredProcessor();
    }

    return { id: null, manager: null, processed: null };
  }

  #handleProcessorFailure(desired, error, { silent = false } = {}) {
    if (desired.external) {
      desired.external.onFailure?.(error);
    } else {
      this.#revertBlurPreference({ silent });
    }
  }

  // Builds the effect pipeline without touching manager state, so callers can
  // validate that the world hasn't changed across the await before wiring
  // the result in. Returns { manager: null, error } when the effect can't start.
  async #createProcessor(desired, rawStream) {
    if (desired.external) {
      let manager;
      try {
        manager = desired.external.create();
        const processed = await manager.setup(rawStream);
        processed.getVideoTracks().forEach((track) => {
          track.contentHint = "motion";
        });
        return { manager, processed };
      } catch (error) {
        liveLog.warn(
          `[live] failed to start video processor "${desired.id}"`,
          error
        );
        try {
          manager?.teardown?.();
        } catch {
          // ignore cleanup failure
        }
        return { manager: null, processed: null, error };
      }
    }

    const manager = new BackgroundBlurManager();
    try {
      const processed = await manager.setup(rawStream, this.blurAmount);
      processed.getVideoTracks().forEach((track) => {
        track.contentHint = "motion";
      });
      return { manager, processed };
    } catch (error) {
      liveLog.warn("[live] failed to start background blur", error);
      manager.teardown();
      return { manager: null, processed: null, error };
    }
  }

  #teardownEffects() {
    this.#activeProcessor?.teardown();
    this.#activeProcessor = null;
    this.activeProcessorId = null;

    if (this.#rawStream) {
      if (this.#rawStream !== this.stream) {
        this.#rawStream.getTracks().forEach((track) => track.stop());
      }
      this.#rawStream = null;
    }
  }

  #ownsPipeline(epoch, stream, kind) {
    return (
      epoch === this.#epoch && this.stream === stream && this.kind === kind
    );
  }

  #handleTrackEnded(epoch, endedKind) {
    if (epoch !== this.#epoch || endedKind !== this.kind) {
      return;
    }
    this.stop()
      .then(() => {
        if (endedKind === "screen") {
          this.#onScreenShareEnded?.();
        }
      })
      .catch(() => {
        liveLog.warn("[live] failed to stop local video");
      });
  }

  #applyContentHint() {
    if (this.kind !== "screen") {
      return;
    }
    const track = this.stream?.getVideoTracks?.()?.[0];
    if (track && "contentHint" in track) {
      track.contentHint =
        this.#getScreenContent() === SCREEN_CONTENT_MOTION
          ? "motion"
          : "detail";
    }
  }

  async #applyQuality(roomId) {
    const peers = this.#peerManager.getRoomPeers(roomId);
    if (!peers || !this.kind) {
      return;
    }

    const sendingSenders = [];
    for (const [, pc] of peers) {
      const sender = PeerManager.videoTransceiverFor(pc)?.sender;
      if (sender?.track) {
        sendingSenders.push(sender);
      }
    }

    await applyVideoQuality(sendingSenders, this.kind, {
      tier:
        this.kind === "screen"
          ? this.#getScreenQuality(roomId)
          : this.#getCameraQuality(roomId),
      screenContent: this.#getScreenContent(),
    });
  }

  #broadcastState(roomId) {
    const video = this.kind === "camera";
    const screen = this.kind === "screen";

    this.#setParticipantVideoState(roomId, {
      is_video_on: video,
      is_screen_sharing: screen,
    });

    return ajax(`/live/rooms/${roomId}/state`, {
      type: "POST",
      data: {
        video,
        screen,
        participant_session_id: this.#getParticipantSessionId(roomId),
      },
    });
  }
}
