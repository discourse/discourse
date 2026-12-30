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
import { activeLiveVideoProcessors } from "./media-processors.js";
import PeerManager from "./peer-manager.js";
import { SCREEN_CONTENT_MOTION } from "./quality-preferences.js";
import {
  applyScreenAudioQuality,
  applyVideoQuality,
  screenCaptureFramerate,
} from "./video-quality.js";

const BUILTIN_BLUR_ID = "background-blur";

// Owns the local video pipelines: independent camera and screen-share capture,
// optional camera video effects (built-in background blur or registered
// external processors), device switching, per-peer sender sync and the
// is_video_on/is_screen_sharing state broadcast.
export default class LocalVideoManager {
  @tracked cameraStream = null;
  @tracked screenStream = null;
  @tracked blurEnabled = BackgroundBlurManager.isPreferred();
  @tracked blurAmount = BackgroundBlurManager.storedAmount();
  @tracked inputDeviceId = preferredVideoInputDeviceId();
  @tracked activeProcessorId = null;

  #rawStream = null;
  #activeProcessor = null;

  // All async mutations of the camera pipeline (blur toggle, device switch)
  // run through this queue so they can't interleave, and each op validates
  // the epoch after every await so a camera stop/restart during the await
  // (which can take seconds on first model load) is detected instead of
  // resurrecting streams that were already stopped.
  #queue = Promise.resolve();
  #cameraEpoch = 0;
  #screenEpoch = 0;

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
  #shouldKeepCameraWhileScreenSharing;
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
    this.#shouldKeepCameraWhileScreenSharing =
      options.shouldKeepCameraWhileScreenSharing ?? (() => true);
    this.#isBlurAllowed = options.isBlurAllowed;
    this.#setParticipantVideoState = options.setParticipantVideoState;
    this.#showError = options.showError;
    this.#onScreenShareEnded = options.onScreenShareEnded;
  }

  get blurSupported() {
    return BackgroundBlurManager.isSupported();
  }

  get cameraActive() {
    return !!this.cameraStream;
  }

  get screenActive() {
    return !!this.screenStream;
  }

  get active() {
    return this.cameraActive || this.screenActive;
  }

  // Compatibility getters for single-stream callers.
  get stream() {
    return this.screenStream ?? this.cameraStream;
  }

  get kind() {
    if (this.screenStream) {
      return "screen";
    }
    if (this.cameraStream) {
      return "camera";
    }
    return null;
  }

  get cameraTrack() {
    return this.cameraStream?.getVideoTracks()?.[0] || null;
  }

  get screenTrack() {
    return this.screenStream?.getVideoTracks()?.[0] || null;
  }

  get track() {
    return this.cameraTrack || this.screenTrack;
  }

  get screenAudioTrack() {
    return this.screenStream?.getAudioTracks()?.[0] || null;
  }

  cameraTrackFor(roomId, remoteUserId) {
    const track = this.cameraTrack;
    if (!track) {
      return null;
    }
    return this.#peerWatching(roomId, remoteUserId) ? track : null;
  }

  screenTrackFor(roomId, remoteUserId) {
    const track = this.screenTrack;
    if (!track) {
      return null;
    }
    return this.#peerWatching(roomId, remoteUserId) ? track : null;
  }

  trackFor(roomId, remoteUserId) {
    return this.cameraTrackFor(roomId, remoteUserId);
  }

  screenAudioTrackFor(roomId, remoteUserId) {
    if (!this.screenAudioTrack) {
      return null;
    }
    return this.screenTrackFor(roomId, remoteUserId)
      ? this.screenAudioTrack
      : null;
  }

  destroy() {
    this.#cameraEpoch++;
    this.#screenEpoch++;
    this.cameraStream?.getTracks().forEach((track) => track.stop());
    this.screenStream?.getTracks().forEach((track) => track.stop());
    this.cameraStream = null;
    this.screenStream = null;
    this.#teardownEffects();
  }

  async toggleCamera() {
    if (this.cameraActive) {
      await this.stopCamera();
      return;
    }

    await this.start("camera");
  }

  async toggleScreenShare() {
    if (this.screenActive) {
      await this.stopScreen();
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

    const track = stream.getVideoTracks()[0];
    if (!track) {
      stream.getTracks().forEach((streamTrack) => streamTrack.stop());
      return;
    }

    if (kind === "screen") {
      if (this.screenActive) {
        await this.stopScreen({ broadcast: false });
      }
      if (this.cameraActive && !this.#shouldKeepCameraWhileScreenSharing()) {
        await this.stopCamera({ broadcast: false });
      }
    } else {
      if (this.cameraActive) {
        await this.stopCamera({ broadcast: false });
      }
      if (this.screenActive && !this.#shouldKeepCameraWhileScreenSharing()) {
        await this.stopScreen({ broadcast: false });
      }
    }

    // Steers the encoder's sharpness/smoothness trade-off; the matching
    // degradationPreference is applied per-sender in applyVideoQuality.
    if (kind === "screen") {
      if ("contentHint" in track) {
        track.contentHint =
          this.#getScreenContent() === SCREEN_CONTENT_MOTION
            ? "motion"
            : "detail";
      }
    } else {
      track.contentHint = "motion";
    }

    const epoch = kind === "screen" ? ++this.#screenEpoch : ++this.#cameraEpoch;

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
          epoch === this.#cameraEpoch &&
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

    if (kind === "screen") {
      this.screenStream = outgoingStream;
    } else {
      this.cameraStream = outgoingStream;
    }

    try {
      await this.#broadcastState(roomId);
    } catch (error) {
      if (kind === "screen") {
        await this.stopScreen({ broadcast: false });
      } else {
        await this.stopCamera({ broadcast: false });
      }
      if (!silent) {
        popupAjaxError(error);
      }
      return;
    }

    if (!this.#ownsPipeline(epoch, outgoingStream, kind)) {
      return;
    }
    if (shouldContinue && !shouldContinue()) {
      if (kind === "screen") {
        await this.stopScreen();
      } else {
        await this.stopCamera();
      }
      return;
    }

    await this.syncSenders(roomId);

    if (!this.#ownsPipeline(epoch, outgoingStream, kind)) {
      return;
    }
    if (shouldContinue && !shouldContinue()) {
      if (kind === "screen") {
        await this.stopScreen();
      } else {
        await this.stopCamera();
      }
      return;
    }

    // Applies any effect preference change that raced this startup (e.g. a
    // toggle was flipped while the model loaded for the initial wrap).
    if (kind === "camera") {
      this.#enqueueOp(() => this.#reconcileEffectsOp());
    }
  }

  async stopCamera({ broadcast = true } = {}) {
    // Invalidates any queued pipeline op that is mid-await on this session.
    this.#cameraEpoch++;

    const roomId = this.#getFirstActiveRoomId();
    const stream = this.cameraStream;

    this.cameraStream = null;

    stream?.getTracks().forEach((track) => track.stop());
    this.#teardownEffects();

    if (roomId) {
      await this.syncSenders(roomId);
      if (broadcast) {
        await this.#broadcastState(roomId).catch(() => {});
      }
    }
  }

  async stopScreen({ broadcast = true } = {}) {
    this.#screenEpoch++;

    const roomId = this.#getFirstActiveRoomId();
    const stream = this.screenStream;

    this.screenStream = null;

    stream?.getTracks().forEach((track) => track.stop());

    if (roomId) {
      await this.syncSenders(roomId);
      if (broadcast) {
        await this.#broadcastState(roomId).catch(() => {});
      }
    }
  }

  async stop({ broadcast = true } = {}) {
    // Invalidates any queued pipeline op that is mid-await on this session.
    this.#cameraEpoch++;
    this.#screenEpoch++;

    const roomId = this.#getFirstActiveRoomId();
    const cameraStream = this.cameraStream;
    const screenStream = this.screenStream;

    this.cameraStream = null;
    this.screenStream = null;

    cameraStream?.getTracks().forEach((track) => track.stop());
    screenStream?.getTracks().forEach((track) => track.stop());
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
    if (!roomId || !this.active) {
      return;
    }

    if (this.cameraActive) {
      const track =
        this.#rawStream?.getVideoTracks?.()?.[0] ??
        this.cameraStream?.getVideoTracks?.()?.[0];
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

  // Each peer has dedicated camera and screen senders, so video is only
  // attached toward peers currently watching the room page — every skipped
  // peer saves an entire encoder session, not just bandwidth.
  async syncSenders(roomId) {
    if (!this.#isMeshRoom(roomId)) {
      // The SFU is published to once regardless of watchers; per-watcher
      // receive gating happens on the subscriber side instead
      // (setVideoSubscriptionsEnabled).
      await this.#getLivekitSession(roomId)?.syncLocalVideo({
        cameraTrack: this.cameraTrack,
        screenTrack: this.screenTrack,
        screenAudioTrack: this.screenAudioTrack,
      });
      return;
    }

    const peers = this.#peerManager.getRoomPeers(roomId);
    if (!peers) {
      return;
    }

    for (const [remoteUserId, pc] of peers) {
      const desiredCamera = this.cameraTrackFor(roomId, remoteUserId);
      const desiredScreen = this.screenTrackFor(roomId, remoteUserId);

      const videoTransceiver = PeerManager.videoTransceiverFor(pc);
      const screenTransceiver = PeerManager.screenVideoTransceiverFor(pc);

      if (PeerManager.hasNegotiatedScreenVideo(pc)) {
        if (
          videoTransceiver &&
          videoTransceiver.sender.track !== desiredCamera
        ) {
          try {
            await videoTransceiver.sender.replaceTrack(desiredCamera);
          } catch {
            liveLog.warn("[live] failed to sync camera video sender for peer");
          }
        }

        if (
          screenTransceiver &&
          screenTransceiver.sender.track !== desiredScreen
        ) {
          try {
            await screenTransceiver.sender.replaceTrack(desiredScreen);
          } catch {
            liveLog.warn("[live] failed to sync screen video sender for peer");
          }
        }
      } else {
        // Older peer with only one negotiated video m-line: prefer screen over
        // camera, matching the pre-dual-video behavior.
        const desiredSingle = desiredScreen || desiredCamera;
        if (
          videoTransceiver &&
          videoTransceiver.sender.track !== desiredSingle
        ) {
          try {
            await videoTransceiver.sender.replaceTrack(desiredSingle);
          } catch {
            liveLog.warn("[live] failed to sync video sender for peer");
          }
        }
      }

      // Screen audio follows the same watching gate as the screen video track,
      // so non-watchers don't get a soundtrack without a picture.
      const desiredAudio = desiredScreen ? this.screenAudioTrack : null;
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

  #peerWatching(roomId, remoteUserId) {
    if (!this.#isActiveRoom(roomId) && !this.#isConnectingRoom(roomId)) {
      return false;
    }

    const room = this.#getRoom(roomId);
    const participant = (room?.active_participants || []).find(
      (entry) => Number(entry?.id) === Number(remoteUserId)
    );

    return !!participant?.watching_video;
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

  #resolveDesiredProcessor(skipIds = new Set()) {
    const external = activeLiveVideoProcessors().find(
      (processor) => !skipIds.has(processor.id)
    );
    if (external) {
      return { id: external.id, external };
    }
    if (
      !skipIds.has(BUILTIN_BLUR_ID) &&
      this.blurEnabled &&
      this.#isBlurAllowed() &&
      this.blurSupported
    ) {
      return { id: BUILTIN_BLUR_ID, external: null };
    }
    return null;
  }

  // Brings the pipeline in line with the active video effect preference:
  // wraps, swaps, or unwraps the published camera stream. A no-op when the
  // camera is off (the preference simply applies at the next camera start) or
  // when the pipeline already matches.
  async #reconcileEffectsOp() {
    if (!this.cameraActive) {
      return;
    }

    const desiredId = this.#resolveDesiredProcessor()?.id ?? null;
    if (desiredId === this.activeProcessorId) {
      return;
    }

    const raw = this.#rawStream ?? this.cameraStream;
    if (!raw) {
      return;
    }

    const epoch = this.#cameraEpoch;
    const previousStream = this.cameraStream;
    const effect = await this.#startEffect(
      raw,
      () =>
        epoch === this.#cameraEpoch &&
        (this.#rawStream ?? this.cameraStream) === raw &&
        this.cameraStream === previousStream,
      { keepId: this.activeProcessorId }
    );

    // Stale, or the fallback landed on the effect that is already running.
    if (!effect || effect.id === this.activeProcessorId) {
      return;
    }

    // Preferences changed while the effect loaded.
    if (
      effect.manager &&
      this.#resolveDesiredProcessor(effect.failedIds)?.id !== effect.id
    ) {
      effect.manager.teardown();
      await this.#reconcileEffectsOp();
      return;
    }

    if (effect.manager) {
      this.#activeProcessor?.teardown();
      this.#activeProcessor = effect.manager;
      this.activeProcessorId = effect.id;
      this.#rawStream = raw;
      this.cameraStream = effect.processed;
    } else {
      this.cameraStream = raw;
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

    if (!this.cameraActive) {
      setPreferredVideoInputDeviceId(deviceId);
      return true;
    }

    const epoch = this.#cameraEpoch;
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

      if (epoch !== this.#cameraEpoch || !this.cameraActive) {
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
    const capture = this.#rawStream ?? this.cameraStream;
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

    if (epoch === this.#cameraEpoch && this.cameraActive) {
      let previousStream;
      try {
        previousStream = await navigator.mediaDevices.getUserMedia({
          video: cameraConstraints(previousDeviceId, this.#getCameraQuality()),
        });
      } catch {
        await this.stopCamera();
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
    if (epoch !== this.#cameraEpoch || !this.cameraActive) {
      newStream.getTracks().forEach((streamTrack) => streamTrack.stop());
      return true;
    }

    if (!track) {
      newStream.getTracks().forEach((streamTrack) => streamTrack.stop());
      return false;
    }

    track.contentHint = "motion";

    const oldStream = this.cameraStream;
    const oldRaw = this.#rawStream;

    const effect = await this.#startEffect(
      newStream,
      () =>
        epoch === this.#cameraEpoch &&
        this.cameraActive &&
        this.cameraStream === oldStream
    );

    if (!effect) {
      newStream.getTracks().forEach((streamTrack) => streamTrack.stop());
      return true;
    }

    this.#activeProcessor?.teardown();
    this.#activeProcessor = effect.manager;
    this.activeProcessorId = effect.id;
    this.#rawStream = effect.manager ? newStream : null;
    this.cameraStream = effect.processed ?? newStream;

    const swappedEpoch = ++this.#cameraEpoch;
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

  // Starts the effect the preferences resolve to, falling through to the next
  // one whenever an effect fails: an external processor may fail without its
  // onFailure disabling it, so failed ids are skipped rather than re-resolved.
  // Stops early when the resolution reaches `keepId`, an effect that is
  // already running. Returns null when `isCurrent` says the pipeline moved on
  // mid-setup.
  async #startEffect(
    stream,
    isCurrent,
    { silent = false, keepId = null } = {}
  ) {
    const failedIds = new Set();
    let desired = this.#resolveDesiredProcessor();

    while (desired && desired.id !== keepId) {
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
          failedIds,
        };
      }

      this.#handleProcessorFailure(desired, result.error, { silent });
      failedIds.add(desired.id);
      desired = this.#resolveDesiredProcessor(failedIds);
    }

    return {
      id: desired?.id ?? null,
      manager: null,
      processed: null,
      failedIds,
    };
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
      if (this.#rawStream !== this.cameraStream) {
        this.#rawStream.getTracks().forEach((track) => track.stop());
      }
      this.#rawStream = null;
    }
  }

  #ownsPipeline(epoch, stream, kind) {
    if (kind === "screen") {
      return epoch === this.#screenEpoch && this.screenStream === stream;
    }
    return epoch === this.#cameraEpoch && this.cameraStream === stream;
  }

  #handleTrackEnded(epoch, endedKind) {
    if (endedKind === "screen") {
      if (epoch !== this.#screenEpoch || !this.screenActive) {
        return;
      }
      this.stopScreen()
        .then(() => {
          this.#onScreenShareEnded?.();
        })
        .catch(() => {
          liveLog.warn("[live] failed to stop local screen share");
        });
      return;
    }

    if (epoch !== this.#cameraEpoch || !this.cameraActive) {
      return;
    }
    this.stopCamera().catch(() => {
      liveLog.warn("[live] failed to stop local camera");
    });
  }

  #applyContentHint() {
    const track = this.screenTrack;
    if (track && "contentHint" in track) {
      track.contentHint =
        this.#getScreenContent() === SCREEN_CONTENT_MOTION
          ? "motion"
          : "detail";
    }
  }

  async #applyQuality(roomId) {
    const peers = this.#peerManager.getRoomPeers(roomId);
    if (!peers || !this.active) {
      return;
    }

    const cameraSenders = [];
    const screenSenders = [];
    for (const [, pc] of peers) {
      const videoSender = PeerManager.videoTransceiverFor(pc)?.sender;
      const screenSender = PeerManager.screenVideoTransceiverFor(pc)?.sender;

      if (PeerManager.hasNegotiatedScreenVideo(pc)) {
        if (videoSender?.track) {
          cameraSenders.push(videoSender);
        }
        if (screenSender?.track) {
          screenSenders.push(screenSender);
        }
      } else if (videoSender?.track) {
        if (this.screenTrack && videoSender.track === this.screenTrack) {
          screenSenders.push(videoSender);
        } else {
          cameraSenders.push(videoSender);
        }
      }
    }

    if (cameraSenders.length) {
      await applyVideoQuality(cameraSenders, "camera", {
        tier: this.#getCameraQuality(roomId),
      });
    }

    if (screenSenders.length) {
      await applyVideoQuality(screenSenders, "screen", {
        tier: this.#getScreenQuality(roomId),
        screenContent: this.#getScreenContent(),
      });
    }
  }

  #broadcastState(roomId) {
    const video = this.cameraActive;
    const screen = this.screenActive;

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
