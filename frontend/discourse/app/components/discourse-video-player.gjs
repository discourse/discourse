import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import didInsert from "@ember/render-modifiers/modifiers/did-insert";
import { service } from "@ember/service";
import { trustHTML } from "@ember/template";
import { ajax } from "discourse/lib/ajax";
import loadHls from "discourse/lib/load-hls";
import { clipboardCopy } from "discourse/lib/utilities";
import {
  findStoryboardCue,
  formatVideoDuration,
  parseStoryboardVtt,
  parseTimestampHash,
} from "discourse/lib/video-storyboard";
import DButton from "discourse/ui-kit/d-button";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";
import DNativeSelect from "discourse/ui-kit/d-native-select";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";

const AUTO_QUALITY = -1;
const IN_PROGRESS_STATES = [
  "pending_upload",
  "queued",
  "probing",
  "processing",
];
const PLAYBACK_RATES = [0.5, 0.75, 1, 1.25, 1.5, 2];
const SHORT_SILENT_MAX_MS = 60_000;
const KEYBOARD_SEEK_SECONDS = 5;
const MIN_REFRESH_INTERVAL_MS = 30_000;
// Asks the message bus for the last message published, then the new ones.
const FROM_LAST_MESSAGE = -2;

function resolutionLabel(height) {
  return i18n("video_platform.resolution", { height });
}

function rateLabel(rate) {
  return i18n("video_platform.playback_rate", { rate });
}

// A bare HTTP status tells a reader nothing, so only the server's own words are shown.
function playbackErrorMessage(error) {
  return (
    error.jqXHR?.responseJSON?.errors?.[0] ||
    i18n("video_platform.playback_error")
  );
}

function initialState(asset, fallbackUrl) {
  if (asset) {
    return asset.state ?? "queued";
  }
  return fallbackUrl ? "ready" : "queued";
}

function isHlsUrl(url) {
  return /\.m3u8(\?|$)/i.test(url) || url.includes("/manifest/");
}

export default class DiscourseVideoPlayer extends Component {
  @service capabilities;
  @service messageBus;
  @service site;
  @service toasts;
  @service videoPlaybackCoordinator;

  @tracked assetState = initialState(this.args.asset, this.args.fallbackUrl);
  @tracked progressPercent = this.args.asset?.progress_percent ?? 0;
  @tracked manifestUrl = this.args.asset?.manifest_url;
  @tracked
  posterUrl = this.args.asset?.poster_url ?? this.args.posterUrl ?? null;
  @tracked storyboardUrl = this.args.asset?.storyboard_url;
  @tracked fallbackMp4Url = this.args.asset?.fallback_mp4_url;
  @tracked tracks = this.args.asset?.tracks ?? [];
  @tracked renditions = this.args.asset?.renditions ?? [];
  @tracked width = this.args.asset?.width;
  @tracked height = this.args.asset?.height;
  @tracked durationMs = this.args.asset?.duration_ms;
  @tracked hasAudio = this.args.asset?.has_audio ?? true;

  @tracked isActivated = false;
  @tracked isLoading = false;
  @tracked playbackError = null;
  @tracked levels = [];
  @tracked selectedLevel = AUTO_QUALITY;
  @tracked playbackRate = 1;
  @tracked loopMode = false;
  @tracked captionsEnabled = false;
  @tracked currentSeconds = 0;
  @tracked storyboardCues = [];
  @tracked hoverCue = null;
  @tracked hoverTimeLabel = null;
  @tracked hoverPercent = 0;

  #hls = null;
  #videoEl = null;
  #subscribedChannel = null;
  #storyboardLoaded = false;
  #playbackFetchedAt = 0;
  #playbackExpiresAt = null;
  #sourceUrl = null;
  #playingFallback = false;
  #recovering = false;

  #onMessageBusUpdate = (data) => {
    if (!data) {
      return;
    }

    const update = {};
    for (const [key, value] of Object.entries(data)) {
      if (value !== null && value !== undefined) {
        update[key] = value;
      }
    }

    this.#applyAsset(update);
    this.args.onAssetUpdate?.(update);

    if (!this.isProcessing) {
      this.#unsubscribeMessageBus();
    }
  };

  constructor() {
    super(...arguments);
    this.#subscribeIfProcessing();
  }

  willDestroy() {
    super.willDestroy(...arguments);
    this.#unsubscribeMessageBus();
    this.#rememberPosition();
    this.#destroyHls();
    this.videoPlaybackCoordinator.unregister(this);
  }

  get token() {
    return this.args.asset?.token;
  }

  get isProcessing() {
    return IN_PROGRESS_STATES.includes(this.assetState);
  }

  get isFailed() {
    return this.assetState === "failed";
  }

  get isTranscoded() {
    return this.assetState === "ready";
  }

  get originalUrl() {
    const asset = this.args.asset;
    if (asset && !asset.original_playable) {
      return null;
    }
    return this.args.fallbackUrl || null;
  }

  get isPlayable() {
    return this.isTranscoded || Boolean(this.originalUrl);
  }

  get showsProcessingNotice() {
    return this.isProcessing && this.isPlayable;
  }

  /** Shown before playback starts, so that starting it moves nothing on the page. */
  get showsControls() {
    return !this.args.compact && (this.isActivated || this.isPlayable);
  }

  get streamUrl() {
    if (!this.isTranscoded) {
      return this.originalUrl;
    }
    return this.manifestUrl || this.fileUrl;
  }

  get fileUrl() {
    return this.fallbackMp4Url || this.originalUrl;
  }

  get downloadUrl() {
    return this.site.video_platform?.allow_original_download
      ? this.fileUrl
      : null;
  }

  get aspectRatioStyle() {
    const w = this.width || 16;
    const h = this.height || 9;
    return trustHTML(`aspect-ratio: ${w} / ${h};`);
  }

  get durationSeconds() {
    return Math.round((this.durationMs || 0) / 1000);
  }

  get durationLabel() {
    return this.durationMs ? formatVideoDuration(this.durationMs, true) : null;
  }

  get currentTimeLabel() {
    return formatVideoDuration(this.currentSeconds, false);
  }

  get maxResolutionLabel() {
    const heights = (this.renditions || [])
      .map((r) => r.height)
      .filter((h) => Number.isFinite(h) && h > 0);
    const maxH = heights.length ? Math.max(...heights) : this.height;
    return maxH ? resolutionLabel(maxH) : null;
  }

  get supportsLoopMode() {
    return (
      !this.hasAudio &&
      this.durationMs > 0 &&
      this.durationMs <= SHORT_SILENT_MAX_MS
    );
  }

  get playbackRates() {
    return PLAYBACK_RATES;
  }

  get autoQuality() {
    return AUTO_QUALITY;
  }

  get supportsPiP() {
    return (
      typeof document !== "undefined" &&
      Boolean(document.pictureInPictureEnabled)
    );
  }

  get hasQualityLevels() {
    return this.levels.length > 1;
  }

  get hoverPreviewStyle() {
    if (!this.hoverCue) {
      return trustHTML("");
    }
    const left = Math.max(8, Math.min(92, this.hoverPercent));
    if (this.hoverCue.rect) {
      const { x, y, w, h } = this.hoverCue.rect;
      return trustHTML(
        `left: ${left}%; width: ${w}px; height: ${h}px; background-image: url('${this.hoverCue.url}'); background-position: -${x}px -${y}px;`
      );
    }
    return trustHTML(
      `left: ${left}%; background-image: url('${this.hoverCue.url}');`
    );
  }

  get #usesSignedPlayback() {
    return Boolean(this.token && this.args.asset.secure && this.isTranscoded);
  }

  get #lacksManifest() {
    return Boolean(this.token && this.isTranscoded && !this.manifestUrl);
  }

  pauseFromCoordinator() {
    if (this.#videoEl && !this.#videoEl.paused) {
      this.#videoEl.pause();
    }
  }

  startFromLink() {
    if (!this.#videoEl) {
      this.activatePlayer();
      return;
    }

    const seconds = this.videoPlaybackCoordinator.takeLinkedStart(this);
    if (seconds !== null) {
      this.#focusLinkedVideo();
      this.#videoEl.currentTime = seconds;
      this.#attemptAutoplay();
    }
  }

  @action
  async activatePlayer() {
    if (this.isLoading || !this.isPlayable) {
      return;
    }

    this.playbackError = null;
    this.isLoading = true;

    try {
      if (this.#usesSignedPlayback || this.#lacksManifest) {
        await this.#fetchPlayback();
      }
      this.isActivated = true;
    } catch (error) {
      this.playbackError = playbackErrorMessage(error);
    } finally {
      this.isLoading = false;
    }
  }

  @action
  registerInPost() {
    if (this.args.placeInPost) {
      this.videoPlaybackCoordinator.registerInPost(this, this.args.placeInPost);
    }
  }

  @action
  setupVideoElement(videoEl) {
    this.#videoEl = videoEl;
    // A speed picked before playback started; loading a source resets the current one.
    videoEl.defaultPlaybackRate = this.playbackRate;
    videoEl.playbackRate = this.playbackRate;

    const linkedStart = this.videoPlaybackCoordinator.takeLinkedStart(this);
    if (linkedStart !== null) {
      this.#focusLinkedVideo();
    }

    this.#loadSource(
      linkedStart ??
        this.videoPlaybackCoordinator.positionFor(this.token) ??
        parseTimestampHash()
    );
  }

  @action
  handlePlay() {
    this.videoPlaybackCoordinator.registerPlay(this);

    if (this.#playbackExpiresAt && Date.now() >= this.#playbackExpiresAt) {
      this.#refreshPlayback();
    }
  }

  @action
  handleTimeUpdate(event) {
    const seconds = Math.floor(event.target.currentTime);
    if (seconds !== this.currentSeconds) {
      this.currentSeconds = seconds;
    }
  }

  @action
  handleVideoError() {
    // While the adaptive stream is attached, its own error events decide what is fatal.
    if (!this.#hls) {
      this.#recoverFromFailure();
    }
  }

  @action
  selectQuality(value) {
    this.selectedLevel = Number(value);
    if (this.#hls) {
      this.#hls.currentLevel = this.selectedLevel;
    }
  }

  @action
  selectPlaybackRate(value) {
    this.playbackRate = Number(value);
    if (this.#videoEl) {
      this.#videoEl.playbackRate = this.playbackRate;
    }
  }

  @action
  toggleLoopMode() {
    this.loopMode = !this.loopMode;
    if (this.#videoEl) {
      this.#videoEl.loop = this.loopMode;
      this.#videoEl.muted = this.loopMode;
    }
  }

  @action
  toggleCaptions() {
    this.captionsEnabled = !this.captionsEnabled;
    if (this.#videoEl?.textTracks?.length) {
      for (const track of this.#videoEl.textTracks) {
        track.mode = this.captionsEnabled ? "showing" : "hidden";
      }
    }
  }

  @action
  async togglePictureInPicture() {
    if (!this.#videoEl || !this.supportsPiP) {
      return;
    }
    try {
      if (document.pictureInPictureElement) {
        await document.exitPictureInPicture();
      } else {
        await this.#videoEl.requestPictureInPicture();
      }
    } catch {
      // The browser refuses when the request doesn't come from a user gesture.
    }
  }

  @action
  async copyTimestampLink() {
    const seconds = Math.floor(this.#videoEl?.currentTime || 0);
    try {
      await clipboardCopy(
        this.args.timestampUrl?.(seconds) ?? this.#pageUrlAt(seconds)
      );
      this.toasts.success({
        duration: "short",
        data: {
          message: i18n("video_platform.timestamp_copied", {
            time: formatVideoDuration(seconds, false),
          }),
        },
      });
    } catch {
      // Nothing to tell the user when the clipboard is unavailable.
    }
  }

  @action
  handleStoryboardHover(event) {
    const ratio = this.#pointerRatio(event);
    if (ratio === null || !this.storyboardCues.length) {
      return;
    }
    const seconds = this.durationSeconds * ratio;
    this.hoverPercent = ratio * 100;
    this.hoverTimeLabel = formatVideoDuration(seconds, false);
    this.hoverCue = findStoryboardCue(this.storyboardCues, seconds);
  }

  @action
  clearStoryboardHover() {
    this.hoverCue = null;
    this.hoverTimeLabel = null;
  }

  @action
  seekFromStoryboardBar(event) {
    const ratio = this.#pointerRatio(event);
    if (ratio !== null && this.#videoEl) {
      this.#videoEl.currentTime = this.durationSeconds * ratio;
    }
  }

  @action
  seekWithKeyboard(event) {
    const direction = { ArrowLeft: -1, ArrowRight: 1 }[event.key];
    if (!direction || !this.#videoEl) {
      return;
    }
    event.preventDefault();
    this.#videoEl.currentTime = Math.max(
      0,
      Math.min(
        this.durationSeconds,
        this.#videoEl.currentTime + direction * KEYBOARD_SEEK_SECONDS
      )
    );
  }

  #applyAsset(asset) {
    this.assetState = asset.state ?? this.assetState;
    this.progressPercent = asset.progress_percent ?? this.progressPercent;
    this.manifestUrl = asset.manifest_url ?? this.manifestUrl;
    this.posterUrl = asset.poster_url ?? this.posterUrl;
    this.storyboardUrl = asset.storyboard_url ?? this.storyboardUrl;
    this.fallbackMp4Url = asset.fallback_mp4_url ?? this.fallbackMp4Url;
    this.tracks = asset.tracks ?? this.tracks;
    this.renditions = asset.renditions ?? this.renditions;
    this.width = asset.width ?? this.width;
    this.height = asset.height ?? this.height;
    this.durationMs = asset.duration_ms ?? this.durationMs;
    this.hasAudio = asset.has_audio ?? this.hasAudio;
  }

  async #fetchPlayback() {
    const playback = await ajax(`/videos/${this.token}/playback`, {
      type: "POST",
    });
    this.#applyAsset(playback);
    this.#playbackFetchedAt = Date.now();
    this.#playbackExpiresAt = this.#usesSignedPlayback
      ? Date.parse(playback.expires_at) || null
      : null;
  }

  /**
   * Signed URLs stop working after a while. A fresh set is fetched and playback resumes
   * where it was, unless one was fetched moments ago, which means the failure is not
   * about expiry.
   */
  async #refreshPlayback() {
    if (
      !this.#usesSignedPlayback ||
      Date.now() - this.#playbackFetchedAt < MIN_REFRESH_INTERVAL_MS
    ) {
      return false;
    }

    const position = this.#videoEl?.currentTime || 0;
    try {
      await this.#fetchPlayback();
    } catch {
      return false;
    }

    if (!this.isDestroying) {
      this.#playingFallback = false;
      await this.#loadSource(position);
    }
    return true;
  }

  async #recoverFromFailure() {
    if (this.#recovering || this.isDestroying) {
      return;
    }
    this.#recovering = true;

    try {
      const position = this.#videoEl?.currentTime || 0;
      if (await this.#refreshPlayback()) {
        return;
      }

      this.#destroyHls();
      if (this.#playingFallback || this.fileUrl === this.#sourceUrl) {
        this.playbackError = i18n("cannot_render_video");
      } else {
        this.#playingFallback = true;
        this.#playFile(this.fileUrl, position);
      }
    } finally {
      this.#recovering = false;
    }
  }

  async #loadSource(startTime) {
    const videoEl = this.#videoEl;
    const url = this.streamUrl;
    if (!url) {
      this.playbackError = i18n("invalid_video_url");
      return;
    }

    this.playbackError = null;
    this.#destroyHls();

    if (!isHlsUrl(url) || this.#supportsNativeHls(videoEl)) {
      this.#playFile(url, startTime);
    } else {
      await this.#playAdaptiveStream(url, startTime);
    }

    if (this.storyboardUrl && !this.#storyboardLoaded) {
      this.#loadStoryboard();
    }
  }

  async #playAdaptiveStream(url, startTime) {
    let Hls;
    try {
      Hls = await loadHls();
    } catch {
      Hls = null;
    }
    if (this.isDestroying) {
      return;
    }
    if (!Hls?.isSupported()) {
      this.#playingFallback = true;
      this.#playFile(this.fileUrl, startTime);
      return;
    }

    const hls = new Hls({
      enableWorker: true,
      lowLatencyMode: false,
      startPosition: startTime || -1,
    });
    this.#hls = hls;

    hls.on(Hls.Events.MANIFEST_PARSED, (_event, data) => {
      this.levels = (data.levels || []).map((level, index) => ({
        index,
        label: level.height
          ? resolutionLabel(level.height)
          : i18n("video_platform.quality_level", { number: index + 1 }),
      }));
      this.#attemptAutoplay();
    });

    hls.on(Hls.Events.ERROR, (_event, data) => {
      if (data.fatal) {
        this.#recoverFromFailure();
      }
    });

    this.#sourceUrl = url;
    hls.loadSource(url);
    hls.attachMedia(this.#videoEl);
  }

  #playFile(url, startTime) {
    if (!url) {
      this.playbackError = i18n("cannot_render_video");
      return;
    }

    const videoEl = this.#videoEl;
    this.#sourceUrl = url;
    videoEl.src = url;
    if (startTime > 0) {
      // Playback asked for any sooner can begin at the start of the video.
      videoEl.addEventListener(
        "loadedmetadata",
        () => {
          videoEl.currentTime = startTime;
          this.#attemptAutoplay();
        },
        { once: true }
      );
    } else {
      this.#attemptAutoplay();
    }
  }

  #attemptAutoplay() {
    // Browsers may refuse to start playback on their own. The controls still work.
    this.#videoEl.play?.()?.catch?.(() => {});
  }

  #rememberPosition() {
    const videoEl = this.#videoEl;
    if (this.token && videoEl) {
      this.videoPlaybackCoordinator.rememberPosition(
        this.token,
        videoEl.ended ? 0 : videoEl.currentTime
      );
    }
  }

  #focusLinkedVideo() {
    // The page scrolls to the video the link leads to on its own.
    this.#videoEl.focus({ preventScroll: true });
  }

  #pageUrlAt(seconds) {
    const url = new URL(window.location.href);
    url.hash = `t=${seconds}`;
    return url.toString();
  }

  #pointerRatio(event) {
    const rect = event.currentTarget.getBoundingClientRect();
    if (rect.width <= 0 || !this.durationSeconds) {
      return null;
    }
    return Math.max(0, Math.min(1, (event.clientX - rect.left) / rect.width));
  }

  #subscribeIfProcessing() {
    if (!this.token || !this.isProcessing) {
      return;
    }
    this.#subscribedChannel = `/video-assets/${this.token}`;
    // The video may have moved on while no player was listening.
    this.messageBus.subscribe(
      this.#subscribedChannel,
      this.#onMessageBusUpdate,
      FROM_LAST_MESSAGE
    );
  }

  #unsubscribeMessageBus() {
    if (this.#subscribedChannel) {
      this.messageBus.unsubscribe(
        this.#subscribedChannel,
        this.#onMessageBusUpdate
      );
      this.#subscribedChannel = null;
    }
  }

  #supportsNativeHls(videoEl) {
    return (
      (this.capabilities.isSafari || this.capabilities.isIOS) &&
      Boolean(videoEl.canPlayType("application/vnd.apple.mpegurl"))
    );
  }

  async #loadStoryboard() {
    this.#storyboardLoaded = true;
    try {
      const response = await fetch(this.storyboardUrl);
      if (response.ok) {
        this.storyboardCues = parseStoryboardVtt(
          await response.text(),
          this.storyboardUrl
        );
      }
    } catch {
      // Seek previews are an extra. Playback works without them.
    }
  }

  #destroyHls() {
    this.#hls?.destroy();
    this.#hls = null;
  }

  <template>
    <div
      class={{dConcatClass
        "discourse-video-player"
        (if @compact "--compact")
        (if this.isProcessing "is-processing")
        (if this.isFailed "is-failed")
        (if this.isActivated "is-activated")
      }}
      data-video-state={{this.assetState}}
      data-video-token={{this.token}}
      ...attributes
      {{didInsert this.registerInPost}}
    >
      <div
        class="discourse-video-player__stage"
        style={{this.aspectRatioStyle}}
      >
        {{#if this.isActivated}}
          <video
            class="discourse-video-player__video"
            controls
            loop={{this.loopMode}}
            muted={{this.loopMode}}
            playsinline
            poster={{this.posterUrl}}
            preload="metadata"
            {{didInsert this.setupVideoElement}}
            {{on "play" this.handlePlay}}
            {{on "timeupdate" this.handleTimeUpdate}}
            {{on "error" this.handleVideoError}}
          >
            {{#each this.tracks as |videoTrack|}}
              {{#if videoTrack.url}}
                <track
                  kind={{videoTrack.kind}}
                  label={{videoTrack.label}}
                  src={{videoTrack.url}}
                  srclang={{videoTrack.language}}
                />
              {{/if}}
            {{/each}}
          </video>
        {{else if this.isPlayable}}
          {{! A plain button, so playback starts within the click the browser requires. }}
          <button
            aria-label={{i18n "play_video"}}
            class="discourse-video-player__poster-button"
            type="button"
            {{on "click" this.activatePlayer}}
          >
            {{#if this.posterUrl}}
              <img
                alt=""
                class="discourse-video-player__poster"
                loading="lazy"
                src={{this.posterUrl}}
              />
            {{/if}}
            <span
              class={{dConcatClass
                "discourse-video-player__play-badge"
                (if this.isLoading "is-loading")
              }}
            >
              {{dIcon (if this.isLoading "spinner" "play")}}
            </span>
            <span class="discourse-video-player__meta-badges">
              {{#if this.maxResolutionLabel}}
                <span
                  class="discourse-video-player__badge"
                >{{this.maxResolutionLabel}}</span>
              {{/if}}
              {{#if this.durationLabel}}
                <span
                  class="discourse-video-player__badge"
                >{{this.durationLabel}}</span>
              {{/if}}
            </span>
          </button>
        {{else if this.isFailed}}
          <div class="discourse-video-player__error-card" role="alert">
            {{dIcon "triangle-exclamation"}}
            <span>{{i18n "video_platform.processing_failed"}}</span>
          </div>
        {{else}}
          <div class="discourse-video-player__status-card" role="status">
            {{#if this.posterUrl}}
              <img
                alt=""
                class="discourse-video-player__poster --dimmed"
                loading="lazy"
                src={{this.posterUrl}}
              />
            {{/if}}
            <div class="discourse-video-player__status-content">
              <DConditionalLoadingSpinner @condition={{true}} @size="small" />
              <span class="discourse-video-player__status-text">
                {{i18n
                  "video_platform.processing_video"
                  progress=this.progressPercent
                }}
              </span>
              <progress
                class="discourse-video-player__progress"
                max="100"
                value={{this.progressPercent}}
              ></progress>
            </div>
          </div>
        {{/if}}

        {{#if this.playbackError}}
          <div class="discourse-video-player__playback-error" role="alert">
            {{dIcon "triangle-exclamation"}}
            <span>{{this.playbackError}}</span>
          </div>
        {{/if}}
      </div>

      {{#if this.showsProcessingNotice}}
        <div class="discourse-video-player__processing-notice" role="status">
          <span>
            {{i18n
              "video_platform.processing_original"
              progress=this.progressPercent
            }}
          </span>
          <progress
            class="discourse-video-player__progress"
            max="100"
            value={{this.progressPercent}}
          ></progress>
        </div>
      {{/if}}

      {{#if this.showsControls}}
        {{#if this.storyboardCues.length}}
          <div
            aria-label={{i18n "video_platform.scrub_preview"}}
            aria-valuemax={{this.durationSeconds}}
            aria-valuemin="0"
            aria-valuenow={{this.currentSeconds}}
            aria-valuetext={{this.currentTimeLabel}}
            class="discourse-video-player__storyboard-bar"
            role="slider"
            tabindex="0"
            {{on "mousemove" this.handleStoryboardHover}}
            {{on "mouseleave" this.clearStoryboardHover}}
            {{on "click" this.seekFromStoryboardBar}}
            {{on "keydown" this.seekWithKeyboard}}
          >
            {{#if this.hoverCue}}
              <div
                class="discourse-video-player__storyboard-popover"
                style={{this.hoverPreviewStyle}}
              >
                <span class="discourse-video-player__storyboard-time">
                  {{this.hoverTimeLabel}}
                </span>
              </div>
            {{/if}}
          </div>
        {{else if this.storyboardUrl}}
          <div
            aria-hidden="true"
            class="discourse-video-player__storyboard-bar --pending"
          ></div>
        {{/if}}

        <div class="discourse-video-player__toolbar">
          <div class="discourse-video-player__toolbar-group">
            {{#if this.hasQualityLevels}}
              <DNativeSelect
                aria-label={{i18n "video_platform.quality"}}
                class="discourse-video-player__quality"
                @includeNone={{false}}
                @onChange={{this.selectQuality}}
                @value={{this.selectedLevel}}
                as |select|
              >
                <select.Option @value={{this.autoQuality}}>
                  {{i18n "video_platform.quality_auto"}}
                </select.Option>
                {{#each this.levels as |level|}}
                  <select.Option @value={{level.index}}>
                    {{level.label}}
                  </select.Option>
                {{/each}}
              </DNativeSelect>
            {{/if}}

            <DNativeSelect
              aria-label={{i18n "video_platform.playback_speed"}}
              class="discourse-video-player__speed"
              @includeNone={{false}}
              @onChange={{this.selectPlaybackRate}}
              @value={{this.playbackRate}}
              as |select|
            >
              {{#each this.playbackRates as |rate|}}
                <select.Option @value={{rate}}>
                  {{rateLabel rate}}
                </select.Option>
              {{/each}}
            </DNativeSelect>
          </div>

          <div class="discourse-video-player__toolbar-group">
            {{#if (and this.isActivated this.tracks.length)}}
              <DButton
                class="btn-flat btn-small discourse-video-player__cc-btn"
                @action={{this.toggleCaptions}}
                @ariaPressed={{this.captionsEnabled}}
                @icon="closed-captioning"
                @title="video_platform.captions"
              />
            {{/if}}

            {{#if this.supportsLoopMode}}
              <DButton
                class="btn-flat btn-small discourse-video-player__loop-btn"
                @action={{this.toggleLoopMode}}
                @ariaPressed={{this.loopMode}}
                @icon="repeat"
                @title="video_platform.loop_mode"
              />
            {{/if}}

            <DButton
              class="btn-flat btn-small discourse-video-player__timestamp-btn"
              @action={{this.copyTimestampLink}}
              @icon="link"
              @title="video_platform.copy_timestamp"
            />

            {{#if (and this.isActivated this.supportsPiP)}}
              <DButton
                class="btn-flat btn-small discourse-video-player__pip-btn"
                @action={{this.togglePictureInPicture}}
                @icon="clone"
                @title="video_platform.picture_in_picture"
              />
            {{/if}}

            {{#if this.downloadUrl}}
              <DButton
                class="btn-flat btn-small discourse-video-player__download-btn"
                download
                @href={{this.downloadUrl}}
                @icon="download"
                @title="video_platform.download_video"
              />
            {{/if}}
          </div>
        </div>
      {{/if}}
    </div>
  </template>
}
