import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { on } from "@ember/modifier";
import { action } from "@ember/object";
import didInsert from "@ember/render-modifiers/modifiers/did-insert";
import { service } from "@ember/service";
import { trustHTML } from "@ember/template";
import { ajax } from "discourse/lib/ajax";
import loadHls from "discourse/lib/load-hls";
import {
  findStoryboardCue,
  formatVideoDuration,
  parseStoryboardVtt,
  parseTimestampHash,
} from "discourse/lib/video-storyboard";
import DButton from "discourse/ui-kit/d-button";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";

const PLAYBACK_RATES = [0.5, 0.75, 1, 1.25, 1.5, 2];
const SHORT_SILENT_MAX_MS = 60_000;

export default class DiscourseVideoPlayer extends Component {
  @service messageBus;
  @service capabilities;
  @service site;
  @service toasts;
  @service videoPlaybackCoordinator;

  @tracked assetState;
  @tracked progressPercent = 0;
  @tracked manifestUrl;
  @tracked posterUrl;
  @tracked storyboardUrl;
  @tracked fallbackMp4Url;
  @tracked tracks = [];
  @tracked renditions = [];
  @tracked width;
  @tracked height;
  @tracked durationMs;
  @tracked hasAudio = true;
  @tracked errorCode;

  @tracked isActivated = false;
  @tracked isLoading = false;
  @tracked playbackError = null;
  @tracked levels = [];
  @tracked selectedLevel = -1; // -1 = Auto
  @tracked playbackRate = 1;
  @tracked loopMode = false;
  @tracked captionsEnabled = false;
  @tracked storyboardCues = [];
  @tracked hoverCue = null;
  @tracked hoverTimeLabel = null;
  @tracked hoverPercent = 0;

  #hls = null;
  #videoEl = null;
  #subscribedChannel = null;
  #storyboardLoaded = false;

  #onMessageBusUpdate = (data) => {
    if (!data) {
      return;
    }
    this.assetState = data.state || this.assetState;
    if (typeof data.progress_percent === "number") {
      this.progressPercent = data.progress_percent;
    }
    if (data.width) {
      this.width = data.width;
    }
    if (data.height) {
      this.height = data.height;
    }
    if (data.duration_ms) {
      this.durationMs = data.duration_ms;
    }
    if (data.manifest_url) {
      this.manifestUrl = data.manifest_url;
    }
    if (data.poster_url) {
      this.posterUrl = data.poster_url;
    }
    if (data.storyboard_url) {
      this.storyboardUrl = data.storyboard_url;
    }
    if (data.fallback_mp4_url) {
      this.fallbackMp4Url = data.fallback_mp4_url;
    }
    if (data.renditions) {
      this.renditions = data.renditions;
    }
    if (data.error_code) {
      this.errorCode = data.error_code;
    }

    if (this.assetState === "ready" || this.assetState === "failed") {
      this.#unsubscribeMessageBus();
    }
  };

  constructor() {
    super(...arguments);
    this.#hydrateFromAsset(this.args.asset);
    this.#subscribeIfProcessing();
  }

  willDestroy() {
    super.willDestroy(...arguments);
    this.#unsubscribeMessageBus();
    this.#destroyHls();
    this.videoPlaybackCoordinator.unregister(this);
  }

  get token() {
    return this.args.asset?.token;
  }

  get isProcessing() {
    return ["pending_upload", "queued", "probing", "processing"].includes(
      this.assetState
    );
  }

  get isFailed() {
    return this.assetState === "failed";
  }

  get isReady() {
    return (
      this.assetState === "ready" || (!this.token && !!this.args.fallbackUrl)
    );
  }

  get aspectRatioStyle() {
    const w = this.width || 16;
    const h = this.height || 9;
    return trustHTML(`aspect-ratio: ${w} / ${h};`);
  }

  get durationLabel() {
    return this.durationMs ? formatVideoDuration(this.durationMs, true) : null;
  }

  get maxResolutionLabel() {
    const heights = (this.renditions || [])
      .map((r) => r.height)
      .filter((h) => Number.isFinite(h) && h > 0);
    const maxH = heights.length ? Math.max(...heights) : this.height;
    return maxH ? `${maxH}p` : null;
  }

  get supportsLoopMode() {
    return (
      !this.hasAudio &&
      this.durationMs > 0 &&
      this.durationMs <= SHORT_SILENT_MAX_MS
    );
  }

  get allowDownload() {
    return (
      this.site.video_platform?.allow_original_download &&
      (this.fallbackMp4Url || this.args.fallbackUrl)
    );
  }

  get playbackRates() {
    return PLAYBACK_RATES;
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

  get progressBarStyle() {
    const pct = Math.max(0, Math.min(100, this.progressPercent || 0));
    return trustHTML(`width: ${pct}%;`);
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

  pauseFromCoordinator() {
    if (this.#videoEl && !this.#videoEl.paused) {
      this.#videoEl.pause();
    }
  }

  @action
  async activatePlayer() {
    if (this.isLoading || !this.isReady) {
      return;
    }

    this.playbackError = null;
    this.isLoading = true;

    try {
      if (this.token && (!this.manifestUrl || this.args.asset?.secure)) {
        const descriptor = await ajax(`/videos/${this.token}/playback`, {
          type: "POST",
        });
        this.#applyPlaybackDescriptor(descriptor);
      }
      this.isActivated = true;
    } catch (e) {
      this.playbackError =
        e?.jqXHR?.responseJSON?.errors?.[0] ||
        i18n("video_platform.playback_error");
    } finally {
      this.isLoading = false;
    }
  }

  @action
  async setupVideoElement(videoEl) {
    this.#videoEl = videoEl;
    const streamUrl =
      this.manifestUrl || this.fallbackMp4Url || this.args.fallbackUrl;

    if (!streamUrl) {
      this.playbackError = i18n("invalid_video_url");
      return;
    }

    const startTime = parseTimestampHash();
    const isHls =
      /\.m3u8(\?|$)/i.test(streamUrl) || streamUrl.includes("/manifest/");

    try {
      if (isHls && !this.#supportsNativeHls(videoEl)) {
        const Hls = await loadHls();
        if (this.isDestroying) {
          return;
        }

        if (Hls.isSupported()) {
          this.#destroyHls();
          const hls = new Hls({
            enableWorker: true,
            lowLatencyMode: false,
            startPosition: startTime || -1,
          });
          this.#hls = hls;

          hls.on(Hls.Events.MANIFEST_PARSED, (_event, data) => {
            this.levels = (data.levels || []).map((lvl, index) => ({
              index,
              height: lvl.height,
              bitrate: lvl.bitrate,
              label: lvl.height ? `${lvl.height}p` : `Level ${index + 1}`,
            }));
            this.#attemptAutoplay(videoEl);
          });

          hls.on(Hls.Events.ERROR, (_event, data) => {
            if (data.fatal) {
              if (this.fallbackMp4Url) {
                this.#destroyHls();
                videoEl.src = this.fallbackMp4Url;
                this.#attemptAutoplay(videoEl);
              } else {
                this.playbackError = i18n("cannot_render_video");
              }
            }
          });

          hls.loadSource(streamUrl);
          hls.attachMedia(videoEl);
        } else if (this.fallbackMp4Url) {
          videoEl.src = this.fallbackMp4Url;
          this.#attemptAutoplay(videoEl);
        } else {
          this.playbackError = i18n("cannot_render_video");
        }
      } else {
        videoEl.src = streamUrl;
        if (startTime && startTime > 0) {
          videoEl.addEventListener(
            "loadedmetadata",
            () => {
              videoEl.currentTime = startTime;
            },
            { once: true }
          );
        }
        this.#attemptAutoplay(videoEl);
      }

      if (this.storyboardUrl && !this.#storyboardLoaded) {
        this.#loadStoryboard();
      }
    } catch {
      this.playbackError = i18n("cannot_render_video");
    }
  }

  @action
  handlePlay() {
    this.videoPlaybackCoordinator.registerPlay(this);
  }

  @action
  selectQuality(event) {
    const levelIndex = Number(event.target.value);
    this.selectedLevel = levelIndex;
    if (this.#hls) {
      this.#hls.currentLevel = levelIndex;
    }
  }

  @action
  selectPlaybackRate(event) {
    const rate = Number(event.target.value);
    this.playbackRate = rate;
    if (this.#videoEl) {
      this.#videoEl.playbackRate = rate;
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
      // Ignore user gesture / browser PiP rejections
    }
  }

  @action
  async copyTimestampLink() {
    const seconds = Math.floor(this.#videoEl?.currentTime || 0);
    const url = new URL(window.location.href);
    url.hash = `t=${seconds}`;
    try {
      await navigator.clipboard?.writeText(url.toString());
      this.toasts.success({
        duration: "short",
        data: {
          message: i18n("video_platform.timestamp_copied", {
            time: formatVideoDuration(seconds, false),
          }),
        },
      });
    } catch {
      // Clipboard unavailable
    }
  }

  @action
  handleStoryboardHover(event) {
    if (!this.storyboardCues.length || !this.durationMs) {
      return;
    }
    const rect = event.currentTarget.getBoundingClientRect();
    if (rect.width <= 0) {
      return;
    }
    const ratio = Math.max(
      0,
      Math.min(1, (event.clientX - rect.left) / rect.width)
    );
    const seconds = (this.durationMs / 1000) * ratio;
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
    if (!this.#videoEl || !this.durationMs) {
      return;
    }
    const rect = event.currentTarget.getBoundingClientRect();
    if (rect.width <= 0) {
      return;
    }
    const ratio = Math.max(
      0,
      Math.min(1, (event.clientX - rect.left) / rect.width)
    );
    this.#videoEl.currentTime = (this.durationMs / 1000) * ratio;
  }

  #hydrateFromAsset(asset) {
    if (!asset) {
      this.assetState = this.args.fallbackUrl ? "ready" : "queued";
      return;
    }
    this.assetState = asset.state || "queued";
    this.progressPercent = asset.progress_percent || 0;
    this.manifestUrl = asset.manifest_url || null;
    this.posterUrl = asset.poster_url || this.args.posterUrl || null;
    this.storyboardUrl = asset.storyboard_url || null;
    this.fallbackMp4Url =
      asset.fallback_mp4_url || this.args.fallbackUrl || null;
    this.tracks = asset.tracks || [];
    this.renditions = asset.renditions || [];
    this.width = asset.width || null;
    this.height = asset.height || null;
    this.durationMs = asset.duration_ms || null;
    this.hasAudio = asset.has_audio ?? true;
    this.errorCode = asset.error_code || null;
  }

  #applyPlaybackDescriptor(descriptor) {
    if (!descriptor) {
      return;
    }
    this.manifestUrl = descriptor.manifest_url || this.manifestUrl;
    this.posterUrl = descriptor.poster_url || this.posterUrl;
    this.storyboardUrl = descriptor.storyboard_url || this.storyboardUrl;
    this.fallbackMp4Url = descriptor.fallback_mp4_url || this.fallbackMp4Url;
    this.tracks = descriptor.tracks || this.tracks;
    this.renditions = descriptor.renditions || this.renditions;
    this.durationMs = descriptor.duration_ms || this.durationMs;
    this.width = descriptor.width || this.width;
    this.height = descriptor.height || this.height;
    this.hasAudio = descriptor.has_audio ?? this.hasAudio;
  }

  #subscribeIfProcessing() {
    if (!this.token || !this.isProcessing) {
      return;
    }
    const channel = `/video-assets/${this.token}`;
    this.#subscribedChannel = channel;
    this.messageBus.subscribe(channel, this.#onMessageBusUpdate);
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
      const resp = await fetch(this.storyboardUrl);
      if (!resp.ok) {
        return;
      }
      const vttText = await resp.text();
      this.storyboardCues = parseStoryboardVtt(vttText, this.storyboardUrl);
    } catch {
      // Non-fatal enhancement
    }
  }

  #attemptAutoplay(videoEl) {
    const playPromise = videoEl.play?.();
    if (playPromise?.catch) {
      playPromise.catch(() => {
        // Autoplay may be blocked in headless/restricted browsers; controls remain playable
      });
    }
  }

  #destroyHls() {
    if (this.#hls) {
      this.#hls.destroy();
      this.#hls = null;
    }
  }

  <template>
    <div
      class="discourse-video-player
        {{if @compact 'discourse-video-player--compact'}}
        {{if this.isProcessing 'is-processing'}}
        {{if this.isFailed 'is-failed'}}
        {{if this.isActivated 'is-activated'}}"
      data-video-state={{this.assetState}}
      data-video-token={{this.token}}
    >
      <div
        class="discourse-video-player__stage"
        style={{this.aspectRatioStyle}}
      >
        {{#if this.isProcessing}}
          <div class="discourse-video-player__status-card" role="status">
            {{#if this.posterUrl}}
              <img
                alt=""
                class="discourse-video-player__poster discourse-video-player__poster--dimmed"
                loading="lazy"
                src={{this.posterUrl}}
              />
            {{/if}}
            <div class="discourse-video-player__status-content">
              <div class="spinner small"></div>
              <div class="discourse-video-player__status-text">
                {{i18n
                  "video_platform.processing_video"
                  progress=this.progressPercent
                }}
              </div>
              <div class="discourse-video-player__progress-track">
                <div
                  class="discourse-video-player__progress-fill"
                  style={{this.progressBarStyle}}
                ></div>
              </div>
            </div>
          </div>
        {{else if this.isFailed}}
          <div class="discourse-video-player__error-card" role="alert">
            {{dIcon "triangle-exclamation"}}
            <span>{{i18n "video_platform.processing_failed"}}</span>
          </div>
        {{else if this.isActivated}}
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

          {{#if this.playbackError}}
            <div class="discourse-video-player__playback-error notice error">
              {{dIcon "triangle-exclamation"}}
              <span>{{this.playbackError}}</span>
            </div>
          {{/if}}
        {{else}}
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
            <span class="discourse-video-player__play-badge">
              {{#if this.isLoading}}
                <span class="spinner small"></span>
              {{else}}
                {{dIcon "play"}}
              {{/if}}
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
        {{/if}}
      </div>

      {{#if (and this.isActivated (not @compact))}}
        {{#if this.storyboardCues.length}}
          <div
            aria-label={{i18n "video_platform.scrub_preview"}}
            class="discourse-video-player__storyboard-bar"
            role="slider"
            tabindex="0"
            {{on "mousemove" this.handleStoryboardHover}}
            {{on "mouseleave" this.clearStoryboardHover}}
            {{on "click" this.seekFromStoryboardBar}}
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
        {{/if}}

        <div class="discourse-video-player__toolbar">
          <div class="discourse-video-player__toolbar-group">
            {{#if this.hasQualityLevels}}
              <label class="discourse-video-player__control">
                <span class="sr-only">{{i18n "video_platform.quality"}}</span>
                <select
                  class="discourse-video-player__select discourse-video-player__quality"
                  {{on "change" this.selectQuality}}
                >
                  <option selected={{eq this.selectedLevel -1}} value="-1">
                    {{i18n "video_platform.quality_auto"}}
                  </option>
                  {{#each this.levels as |lvl|}}
                    <option
                      selected={{eq this.selectedLevel lvl.index}}
                      value={{lvl.index}}
                    >
                      {{lvl.label}}
                    </option>
                  {{/each}}
                </select>
              </label>
            {{/if}}

            <label class="discourse-video-player__control">
              <span class="sr-only">{{i18n
                  "video_platform.playback_speed"
                }}</span>
              <select
                class="discourse-video-player__select discourse-video-player__speed"
                {{on "change" this.selectPlaybackRate}}
              >
                {{#each this.playbackRates as |rate|}}
                  <option selected={{eq this.playbackRate rate}} value={{rate}}>
                    {{rate}}x
                  </option>
                {{/each}}
              </select>
            </label>
          </div>

          <div class="discourse-video-player__toolbar-group">
            {{#if this.tracks.length}}
              <DButton
                class="btn-flat btn-small discourse-video-player__cc-btn
                  {{if this.captionsEnabled 'is-active'}}"
                @action={{this.toggleCaptions}}
                @icon="closed-captioning"
                @title="video_platform.captions"
              />
            {{/if}}

            {{#if this.supportsLoopMode}}
              <DButton
                class="btn-flat btn-small discourse-video-player__loop-btn
                  {{if this.loopMode 'is-active'}}"
                @action={{this.toggleLoopMode}}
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

            {{#if this.supportsPiP}}
              <DButton
                class="btn-flat btn-small discourse-video-player__pip-btn"
                @action={{this.togglePictureInPicture}}
                @icon="clone"
                @title="video_platform.picture_in_picture"
              />
            {{/if}}

            {{#if this.allowDownload}}
              <a
                class="btn btn-flat btn-small discourse-video-player__download-btn"
                download
                href={{this.allowDownload}}
                title={{i18n "video_platform.download_video"}}
              >
                {{dIcon "download"}}
              </a>
            {{/if}}
          </div>
        </div>
      {{/if}}
    </div>
  </template>
}
