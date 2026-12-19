import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import didUpdate from "@ember/render-modifiers/modifiers/did-update";
import { schedule } from "@ember/runloop";
import { service } from "@ember/service";
import { modifier } from "ember-modifier";
import { rmsToPercent, sampleRms } from "discourse/lib/audio-input-level";
import {
  authorizedExtensions,
  authorizesAllExtensions,
} from "discourse/lib/uploads";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import { i18n } from "discourse-i18n";
import Button from "discourse/plugins/chat/discourse/components/chat/composer/button";
import ChatAudioPlayer from "discourse/plugins/chat/discourse/components/chat-audio-player";
import {
  AUDIO_WAVEFORM_VERSION,
  encodeAudioWaveform,
  formatAudioTime,
  normalizeAudioPeaks,
} from "discourse/plugins/chat/discourse/lib/audio-waveform";

const MAX_RECORDING_DURATION_MS = 10 * 60 * 1000;
const MEDIA_RECORDER_TIMESLICE_MS = 1000;
const TIMER_INTERVAL_MS = 250;
const WAVEFORM_SAMPLE_INTERVAL_MS = 50;
const PREVIEW_WAVEFORM_BARS = 96;
const LIVE_WAVEFORM_BARS = 512;
const LIVE_WAVEFORM_HEIGHT = 22;
const LIVE_WAVEFORM_VIEWBOX = `0 0 ${LIVE_WAVEFORM_BARS} ${LIVE_WAVEFORM_HEIGHT}`;
const TOAST_DURATION_MS = 8000;
const RECORDING_FORMATS = [
  { extension: "weba", mimeType: "audio/webm;codecs=opus" },
  { extension: "m4a", mimeType: "audio/mp4" },
  { extension: "ogg", mimeType: "audio/ogg;codecs=opus" },
];

export default class ChatVoiceRecorder extends Component {
  @service a11y;
  @service currentUser;
  @service mediaPlaybackCoordinator;
  @service siteSettings;
  @service toasts;

  @tracked liveWaveform;
  @tracked duration = 0;
  @tracked pausedPreview;
  @tracked state = "idle";

  // The start button hides under the panel and the panel's buttons disable
  // while stopping, so focus would otherwise drop to the page.
  keepFocus = modifier((panel) => {
    const root = panel.parentElement;
    panel.querySelector(".chat-voice-recorder__pause")?.focus();

    return () => {
      const focused = document.activeElement;
      if (focused === document.body || panel.contains(focused)) {
        schedule("afterRender", () =>
          root.querySelector(".chat-voice-recorder__start")?.focus()
        );
      }
    };
  });

  #audioContext;
  #chunks = [];
  #discardRecording = false;
  #destroyed = false;
  #fileExtension;
  #mediaRecorder;
  #recordedBytes = 0;
  #recordingTooLarge = false;
  #requestId = 0;
  #elapsedBeforeSegment = 0;
  #sendWhenReady = false;
  #startedAt;
  #stoppedForSize = false;
  #stream;
  #timer;
  #waveformAnalyser;
  #waveformBuffer;
  #waveformPeaks = [];
  #waveformSource;
  #waveformTimer;

  willDestroy() {
    super.willDestroy(...arguments);
    this.#destroyed = true;
    this.#cleanupCapture();
  }

  get canOfferRecording() {
    return (
      this.siteSettings.chat_voice_recording_enabled &&
      this.args.canAttachUploads &&
      !this.args.disabled &&
      this.recordingFormat
    );
  }

  get canRecord() {
    return this.canOfferRecording && navigator.mediaDevices?.getUserMedia;
  }

  get durationLabel() {
    return formatAudioTime(this.duration / 1000);
  }

  get isActive() {
    return this.state === "recording" || this.isPaused || this.isStopping;
  }

  get isPaused() {
    return this.state === "paused";
  }

  get pauseLabel() {
    return i18n(
      this.isPaused ? "chat.voice_recorder.resume" : "chat.voice_recorder.pause"
    );
  }

  get isRequesting() {
    return this.state === "requesting";
  }

  get isStopping() {
    return this.state === "stopping";
  }

  get requestLabel() {
    return this.isRequesting
      ? i18n("chat.voice_recorder.cancel")
      : i18n("chat.voice_recorder.start");
  }

  get recordingFormat() {
    const MediaRecorder = window.MediaRecorder;
    if (!MediaRecorder?.isTypeSupported) {
      return;
    }

    const staff = !!this.currentUser?.staff;
    const allExtensionsAuthorized = authorizesAllExtensions(
      staff,
      this.siteSettings
    );
    const extensions = authorizedExtensions(staff, this.siteSettings);

    return RECORDING_FORMATS.find(
      ({ extension, mimeType }) =>
        (allExtensionsAuthorized || extensions.includes(extension)) &&
        MediaRecorder.isTypeSupported(mimeType)
    );
  }

  get shouldDisplay() {
    return (
      this.isActive ||
      this.isRequesting ||
      (this.canOfferRecording && !this.args.hasContent)
    );
  }

  @action
  discardOnDraftChange() {
    if (this.state !== "idle") {
      this.#requestId++;
      this.#discardRecording = true;
      this.#cleanupCapture();
      this.state = "idle";
    }
  }

  @action
  cancelRecording() {
    if (this.state !== "recording" && !this.isPaused) {
      return;
    }

    this.#discardRecording = true;
    this.#stopRecording();
    this.a11y.announce(i18n("chat.voice_recorder.cancelled"), "polite");
  }

  @action
  sendRecording() {
    this.#finishRecording({ send: true });
  }

  @action
  togglePause() {
    if (this.isPaused) {
      this.#clearPausedPreview();
      this.#mediaRecorder.resume();
      this.mediaPlaybackCoordinator.pauseActive();
      this.#stream.getAudioTracks().forEach((track) => (track.enabled = true));
      this.#startedAt = performance.now();
      this.state = "recording";
    } else if (this.state === "recording") {
      this.#mediaRecorder.pause();
      this.#stream.getAudioTracks().forEach((track) => (track.enabled = false));
      this.#elapsedBeforeSegment = this.#elapsedDuration();
      this.#startedAt = undefined;
      this.duration = this.#elapsedBeforeSegment;
      this.state = "paused";
      this.#mediaRecorder.requestData();
    }
    this.a11y.announce(
      i18n(
        this.isPaused
          ? "chat.voice_recorder.paused"
          : "chat.voice_recorder.recording"
      ),
      "polite"
    );
  }

  @action
  async startRecording() {
    if (!this.canOfferRecording || this.state !== "idle") {
      return;
    }

    if (!this.canRecord) {
      this.#showCaptureError();
      return;
    }

    this.#prepareWaveformContext();
    const requestId = ++this.#requestId;
    const draft = this.args.draft;
    this.state = "requesting";

    try {
      const stream = await navigator.mediaDevices.getUserMedia({
        audio: {
          autoGainControl: true,
          echoCancellation: true,
          noiseSuppression: true,
        },
      });

      if (
        this.#destroyed ||
        this.state !== "requesting" ||
        requestId !== this.#requestId
      ) {
        stream.getTracks().forEach((track) => track.stop());
        return;
      }

      if (draft !== this.args.draft) {
        stream.getTracks().forEach((track) => track.stop());
        this.discardOnDraftChange();
        return;
      }

      this.#startCapture(stream, draft);
    } catch (error) {
      if (
        this.#destroyed ||
        this.state !== "requesting" ||
        requestId !== this.#requestId
      ) {
        return;
      }

      this.state = "idle";
      this.#cleanupWaveform();
      this.#showCaptureError(error);
    }
  }

  @action
  toggleRecordingRequest() {
    if (this.isRequesting) {
      this.#requestId++;
      this.state = "idle";
      this.#cleanupWaveform();
      this.a11y.announce(i18n("chat.voice_recorder.cancelled"), "polite");
      return;
    }

    this.startRecording();
  }

  async #completeRecording(recorder, draft) {
    const blob = new Blob(this.#chunks, {
      type: recorder.mimeType || this.recordingFormat?.mimeType,
    });
    const discardRecording =
      this.#discardRecording || this.args.draft !== draft;
    const recordingTooLarge = this.#recordingTooLarge;
    const stoppedForSize = this.#stoppedForSize;
    const duration = Math.max(1, this.#elapsedDuration());
    const metadata = this.#audioMetadata(duration);
    const send = this.#sendWhenReady;

    this.#cleanupCapture();
    this.state = "idle";

    if (discardRecording) {
      return;
    }

    if (recordingTooLarge) {
      this.#showError("chat.voice_recorder.maximum_size_exceeded");
      return;
    }

    if (!blob.size) {
      this.#showError("chat.voice_recorder.empty");
      return;
    }

    const file = new File(
      [blob],
      `voice-message-${Date.now()}.${this.#fileExtension}`,
      { lastModified: Date.now(), type: blob.type }
    );

    if (stoppedForSize) {
      this.toasts.default({
        duration: TOAST_DURATION_MS,
        data: { message: i18n("chat.voice_recorder.maximum_size_reached") },
      });
    }

    let added;
    try {
      added = await this.args.onRecordingReady(file, metadata, { send });
    } catch {
      added = false;
    }

    if (added) {
      this.a11y.announce(i18n("chat.voice_recorder.uploading"), "polite");
    } else {
      this.#showError("chat.voice_recorder.upload_failed");
    }
  }

  #cleanupCapture() {
    window.clearInterval(this.#timer);
    this.#timer = undefined;

    if (this.#mediaRecorder) {
      this.#mediaRecorder.ondataavailable = null;
      this.#mediaRecorder.onerror = null;
      this.#mediaRecorder.onstop = null;

      if (this.#mediaRecorder.state !== "inactive") {
        this.#mediaRecorder.stop();
      }
    }

    this.#clearPausedPreview();
    this.#stream?.getTracks().forEach((track) => track.stop());
    this.#stream = undefined;
    this.#mediaRecorder = undefined;
    this.#chunks = [];
    this.#recordedBytes = 0;
    this.#recordingTooLarge = false;
    this.#stoppedForSize = false;
    this.#cleanupWaveform();
    this.duration = 0;
  }

  #showCaptureError(error) {
    const permissionErrors = [
      "NotAllowedError",
      "PermissionDeniedError",
      "SecurityError",
    ];
    let key = "chat.voice_recorder.unavailable";

    if (window.isSecureContext === false) {
      key = "chat.voice_recorder.secure_connection_required";
    } else if (permissionErrors.includes(error?.name)) {
      key = "chat.voice_recorder.permission_denied";
    }

    this.#showError(key);
  }

  #showError(key) {
    this.toasts.error({
      duration: TOAST_DURATION_MS,
      data: { message: i18n(key) },
    });
  }

  #startCapture(stream, draft) {
    const format = this.recordingFormat;
    this.#stream = stream;

    try {
      const recorder = new window.MediaRecorder(stream, {
        mimeType: format.mimeType,
      });

      this.#chunks = [];
      this.#discardRecording = false;
      this.#sendWhenReady = false;
      this.#fileExtension = format.extension;
      this.#mediaRecorder = recorder;
      this.#recordedBytes = 0;
      this.#recordingTooLarge = false;
      this.#stoppedForSize = false;
      this.#elapsedBeforeSegment = 0;
      this.#startedAt = performance.now();
      this.#startWaveformCapture(stream);

      recorder.ondataavailable = (event) => {
        if (event.data?.size) {
          const chunkStored = this.#storeChunk(event.data);
          this.#recordingTooLarge ||= !chunkStored;

          if (
            (this.state === "recording" || this.isPaused) &&
            (!chunkStored ||
              this.#recordedBytes + event.data.size >=
                this.siteSettings.max_attachment_size_kb * 1024)
          ) {
            this.#stoppedForSize = true;
            this.#finishRecording({ send: false });
            return;
          }
        }

        if (this.isPaused) {
          this.#showPausedPreview(recorder);
        }
      };
      recorder.onerror = (event) => {
        recorder.ondataavailable = null;
        recorder.onstop = null;
        this.#discardRecording = true;
        this.#cleanupCapture();
        this.state = "idle";
        this.#showCaptureError(event.error);
      };
      recorder.onstop = () => this.#completeRecording(recorder, draft);

      recorder.start(MEDIA_RECORDER_TIMESLICE_MS);
      this.mediaPlaybackCoordinator.pauseActive();
      this.state = "recording";
      this.#timer = window.setInterval(
        () => this.#updateDuration(),
        TIMER_INTERVAL_MS
      );
      this.a11y.announce(i18n("chat.voice_recorder.recording"), "polite");
    } catch (error) {
      this.#cleanupCapture();
      this.state = "idle";
      this.#showCaptureError(error);
    }
  }

  #finishRecording({ send }) {
    if (this.state !== "recording" && !this.isPaused) {
      return;
    }

    this.#discardRecording = false;
    this.#sendWhenReady = send;
    this.#stopRecording();
  }

  #showPausedPreview(recorder) {
    this.#clearPausedPreview();
    if (!this.#chunks.length) {
      return;
    }

    const blob = new Blob(this.#chunks, {
      type: recorder.mimeType || this.recordingFormat?.mimeType,
    });
    this.pausedPreview = {
      src: URL.createObjectURL(blob),
      waveform: normalizeAudioPeaks(this.#waveformPeaks, PREVIEW_WAVEFORM_BARS),
    };
  }

  #clearPausedPreview() {
    if (this.pausedPreview) {
      URL.revokeObjectURL(this.pausedPreview.src);
      this.pausedPreview = undefined;
    }
  }

  #stopRecording() {
    this.#elapsedBeforeSegment = this.#elapsedDuration();
    this.#startedAt = undefined;
    this.state = "stopping";
    window.clearInterval(this.#timer);
    this.#timer = undefined;
    this.#mediaRecorder?.stop();
  }

  #storeChunk(chunk) {
    const maximumBytes = this.siteSettings.max_attachment_size_kb * 1024;
    if (this.#recordedBytes + chunk.size >= maximumBytes) {
      return false;
    }

    this.#chunks.push(chunk);
    this.#recordedBytes += chunk.size;
    return true;
  }

  #elapsedDuration() {
    return (
      this.#elapsedBeforeSegment +
      (this.#startedAt === undefined ? 0 : performance.now() - this.#startedAt)
    );
  }

  #updateDuration() {
    if (this.isPaused) {
      return;
    }
    this.duration = this.#elapsedDuration();

    if (this.duration >= MAX_RECORDING_DURATION_MS) {
      this.toasts.default({
        duration: TOAST_DURATION_MS,
        data: {
          message: i18n("chat.voice_recorder.maximum_reached", {
            minutes: MAX_RECORDING_DURATION_MS / 60_000,
          }),
        },
      });
      this.#finishRecording({ send: false });
    }
  }

  #audioMetadata(duration) {
    const waveform = encodeAudioWaveform(this.#waveformPeaks);
    if (!waveform) {
      return { audio_duration_ms: Math.round(duration) };
    }

    return {
      audio_duration_ms: Math.round(duration),
      audio_waveform: waveform,
      audio_waveform_version: AUDIO_WAVEFORM_VERSION,
    };
  }

  #cleanupWaveform() {
    window.clearInterval(this.#waveformTimer);
    this.#waveformSource?.disconnect();

    this.#audioContext?.close().catch(() => {});

    this.#audioContext = undefined;
    this.#waveformAnalyser = undefined;
    this.#waveformBuffer = undefined;
    this.#waveformPeaks = [];
    this.liveWaveform = undefined;
    this.#waveformSource = undefined;
    this.#waveformTimer = undefined;
  }

  #sampleWaveform() {
    if (this.isPaused || this.isStopping) {
      return;
    }
    const rms = sampleRms(this.#waveformAnalyser, this.#waveformBuffer);
    this.#waveformPeaks.push(rms);
    const recent = this.#waveformPeaks.slice(-LIVE_WAVEFORM_BARS);
    this.liveWaveform = recent
      .map((level, index) => {
        const x = LIVE_WAVEFORM_BARS - recent.length + index + 0.5;
        const height = Math.max(0.5, Math.sqrt(rmsToPercent(level)));
        return `M${x} ${LIVE_WAVEFORM_HEIGHT / 2 - height}v${height * 2}`;
      })
      .join(" ");
  }

  #prepareWaveformContext() {
    if (!window.AudioContext) {
      return;
    }

    try {
      this.#audioContext ||= new window.AudioContext();
      this.#audioContext.resume().catch(() => {});
    } catch {
      this.#cleanupWaveform();
    }
  }

  #startWaveformCapture(stream) {
    this.#prepareWaveformContext();
    if (!this.#audioContext) {
      return;
    }

    try {
      this.#waveformAnalyser = this.#audioContext.createAnalyser();
      this.#waveformAnalyser.fftSize = 256;
      this.#waveformBuffer = new Uint8Array(this.#waveformAnalyser.fftSize);
      this.#waveformPeaks = [];
      this.#waveformSource = this.#audioContext.createMediaStreamSource(stream);
      this.#waveformSource.connect(this.#waveformAnalyser);
      this.#waveformTimer = window.setInterval(
        () => this.#sampleWaveform(),
        WAVEFORM_SAMPLE_INTERVAL_MS
      );
      this.#sampleWaveform();
    } catch {
      this.#cleanupWaveform();
    }
  }

  <template>
    {{#if this.shouldDisplay}}
      <div
        class={{dConcatClass
          "chat-voice-recorder"
          (if this.isActive "is-active")
          (if this.isPaused "is-paused")
        }}
        {{didUpdate this.discardOnDraftChange @draft}}
      >
        {{#if this.isActive}}
          <div class="chat-voice-recorder__panel" {{this.keepFocus}}>
            <Button
              aria-label={{i18n "chat.voice_recorder.cancel"}}
              class="chat-voice-recorder__cancel"
              disabled={{this.isStopping}}
              title={{i18n "chat.voice_recorder.cancel"}}
              @icon="trash-can"
              {{on "click" this.cancelRecording}}
            />

            <span class="chat-voice-recorder__status">
              {{#if this.pausedPreview}}
                {{#if this.pausedPreview.waveform}}
                  <ChatAudioPlayer
                    @compact={{true}}
                    @durationMs={{this.duration}}
                    @src={{this.pausedPreview.src}}
                    @waveform={{this.pausedPreview.waveform}}
                  />
                {{else}}
                  <audio
                    class="chat-audio-upload"
                    controls
                    src={{this.pausedPreview.src}}
                  ></audio>
                {{/if}}
              {{else}}
                <span
                  aria-hidden="true"
                  class="chat-voice-recorder__indicator"
                ></span>
                <time class="chat-voice-recorder__duration">
                  {{this.durationLabel}}
                </time>
                <span class="chat-voice-recorder__track">
                  {{#if this.liveWaveform}}
                    <svg
                      aria-hidden="true"
                      class="chat-voice-recorder__waveform"
                      preserveAspectRatio="none"
                      viewBox={{LIVE_WAVEFORM_VIEWBOX}}
                    >
                      <path d={{this.liveWaveform}} />
                    </svg>
                  {{/if}}
                </span>
              {{/if}}
            </span>

            <Button
              aria-label={{this.pauseLabel}}
              class="chat-voice-recorder__pause"
              disabled={{this.isStopping}}
              title={{this.pauseLabel}}
              @icon={{if this.isPaused "microphone" "pause"}}
              {{on "click" this.togglePause}}
            />

            <Button
              aria-label={{i18n "chat.voice_recorder.send"}}
              class="-send chat-voice-recorder__send"
              disabled={{this.isStopping}}
              title={{i18n "chat.voice_recorder.send"}}
              @icon={{if this.isStopping "spinner" "paper-plane"}}
              {{on "click" this.sendRecording}}
            />
          </div>
        {{/if}}

        {{! Hidden while recording so the composer row keeps its layout under the panel. }}
        <Button
          aria-label={{this.requestLabel}}
          class="chat-voice-recorder__start"
          title={{this.requestLabel}}
          @icon={{if this.isRequesting "xmark" "microphone"}}
          {{on "click" this.toggleRecordingRequest}}
        />
      </div>
    {{else}}
      {{yield}}
    {{/if}}
  </template>
}
