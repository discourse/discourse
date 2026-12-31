import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { next } from "@ember/runloop";
import { service } from "@ember/service";
import { extractError } from "discourse/lib/ajax-error";
import { clipboardCopy } from "discourse/lib/utilities";
import DButton from "discourse/ui-kit/d-button";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";
import DModal from "discourse/ui-kit/d-modal";
import DTabs from "discourse/ui-kit/d-tabs";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";

export default class LiveObsStreamModal extends Component {
  @service liveWebrtc;
  @service toasts;

  @tracked loading = false;
  @tracked stopping = false;
  @tracked error = null;
  @tracked revealKey = false;
  @tracked activeTab = "connection";

  constructor() {
    super(...arguments);
    if (!this.liveWebrtc.isObsActiveIn(this.room.id)) {
      this.loading = true;
      next(this, () => {
        if (!this.isDestroying) {
          this.#provision();
        }
      });
    }
  }

  get room() {
    return this.args.model.room;
  }

  get ingress() {
    return this.liveWebrtc.isObsActiveIn(this.room.id)
      ? this.liveWebrtc.obsIngress
      : null;
  }

  get isWhip() {
    return this.ingress?.protocol !== "rtmp";
  }

  get protocolLabel() {
    return this.isWhip ? "WHIP" : "RTMP";
  }

  get ingressMode() {
    if (!this.isWhip) {
      return "rtmp";
    }
    return this.ingress?.transcoding ? "whip_transcoded" : "whip_passthrough";
  }

  get encodingIntro() {
    return i18n(`live.obs.encoding.intro_${this.ingressMode}`);
  }

  get encodingSettings() {
    const mode = this.ingressMode;
    const isTranscoded = mode !== "whip_passthrough";

    return [
      {
        key: "video_encoder",
        label: i18n("live.obs.encoding.video_encoder_label"),
        value: i18n("live.obs.encoding.video_encoder_value"),
      },
      {
        key: "resolution_fps",
        label: i18n("live.obs.encoding.resolution_fps_label"),
        value: i18n(
          isTranscoded
            ? "live.obs.encoding.resolution_fps_transcoded"
            : "live.obs.encoding.resolution_fps_passthrough"
        ),
      },
      {
        key: "rate_control",
        label: i18n("live.obs.encoding.rate_control_label"),
        value: i18n("live.obs.encoding.rate_control_value"),
      },
      {
        key: "bitrate",
        label: i18n("live.obs.encoding.bitrate_label"),
        value: i18n(
          isTranscoded
            ? "live.obs.encoding.bitrate_transcoded"
            : "live.obs.encoding.bitrate_passthrough"
        ),
      },
      {
        key: "keyframe_interval",
        label: i18n("live.obs.encoding.keyframe_interval_label"),
        value: i18n("live.obs.encoding.keyframe_interval_value"),
      },
      {
        key: "b_frames",
        label: i18n("live.obs.encoding.b_frames_label"),
        value: i18n(`live.obs.encoding.b_frames_${mode}`),
      },
      {
        key: "profile_tune",
        label: i18n("live.obs.encoding.profile_tune_label"),
        value: i18n(`live.obs.encoding.profile_tune_${mode}`),
      },
      {
        key: "audio",
        label: i18n("live.obs.encoding.audio_label"),
        value: i18n(`live.obs.encoding.audio_${mode}`),
      },
    ];
  }

  get secretLabel() {
    return this.isWhip
      ? i18n("live.obs.bearer_token")
      : i18n("live.obs.stream_key");
  }

  get instructions() {
    return this.isWhip
      ? i18n("live.obs.whip_instructions")
      : i18n("live.obs.rtmp_instructions");
  }

  get statusLabel() {
    return this.ingress?.connected
      ? i18n("live.obs.status_live")
      : i18n("live.obs.status_waiting");
  }

  get statusIcon() {
    return this.ingress?.connected ? "circle-check" : "clock";
  }

  get stopLabel() {
    return this.ingress?.connected
      ? i18n("live.obs.stop_stream")
      : i18n("live.obs.cancel_stream");
  }

  get revealLabel() {
    return this.revealKey
      ? i18n("live.obs.hide_key")
      : i18n("live.obs.reveal_key");
  }

  @action
  setActiveTab(tab) {
    this.activeTab = tab;
  }

  @action
  retry() {
    this.#provision();
  }

  @action
  toggleRevealKey() {
    this.revealKey = !this.revealKey;
  }

  @action
  copyUrl() {
    if (!this.ingress?.url) {
      return;
    }
    clipboardCopy(this.ingress.url);
    this.toasts.success({
      duration: "short",
      data: { message: i18n("live.obs.url_copied") },
    });
  }

  @action
  copyKey() {
    if (!this.ingress?.streamKey) {
      return;
    }
    clipboardCopy(this.ingress.streamKey);
    this.toasts.success({
      duration: "short",
      data: {
        message: this.isWhip
          ? i18n("live.obs.token_copied")
          : i18n("live.obs.key_copied"),
      },
    });
  }

  @action
  async stopStream() {
    this.stopping = true;
    this.error = null;
    try {
      await this.liveWebrtc.stopObsIngress(this.room.id);
      this.args.closeModal();
    } catch (error) {
      this.error = extractError(error) || i18n("live.obs.stop_failed");
    } finally {
      this.stopping = false;
    }
  }

  async #provision() {
    this.loading = true;
    this.error = null;
    try {
      await this.liveWebrtc.startObsIngress(this.room.id);
    } catch (error) {
      this.error = extractError(error) || i18n("live.obs.start_failed");
    } finally {
      this.loading = false;
    }
  }

  <template>
    <DModal
      class="live-obs-stream-modal"
      @closeModal={{@closeModal}}
      @inline={{@inline}}
      @title={{i18n "live.obs.title"}}
    >
      <:body>
        <DConditionalLoadingSpinner @condition={{this.loading}}>
          {{#if this.error}}
            <div class="alert alert-error live-obs-stream-modal__error">
              <p>{{this.error}}</p>
              {{#unless this.ingress}}
                <DButton
                  class="btn-default live-obs-stream-modal__retry"
                  @action={{this.retry}}
                  @label="live.obs.retry"
                />
              {{/unless}}
            </div>
          {{/if}}
          {{#if this.ingress}}
            <div class="live-obs-stream-modal__status-row">
              <span
                class={{dConcatClass
                  "live-obs-stream-modal__status"
                  (if this.ingress.connected "--live" "--waiting")
                }}
              >
                {{dIcon this.statusIcon}}
                {{this.statusLabel}}
              </span>
              <span class="live-obs-stream-modal__protocol">
                {{this.protocolLabel}}
              </span>
            </div>

            <DTabs
              class="live-obs-stream-modal__tabs"
              @active={{this.activeTab}}
              @label={{i18n "live.obs.tabs_label"}}
              @onActivate={{this.setActiveTab}}
              as |tabs|
            >
              <tabs.Tab
                @key="connection"
                @label={{i18n "live.obs.tab_connection"}}
              >
                <div class="live-obs-stream-modal__panel">
                  <div class="live-obs-stream-modal__field">
                    <label
                      class="live-obs-stream-modal__label"
                      for="live-obs-server-url"
                    >
                      {{i18n "live.obs.server_url"}}
                    </label>
                    <div class="live-obs-stream-modal__input-row">
                      <input
                        class="live-obs-stream-modal__input"
                        id="live-obs-server-url"
                        readonly
                        type="text"
                        value={{this.ingress.url}}
                      />
                      <DButton
                        class="btn-default live-obs-stream-modal__copy-url"
                        @action={{this.copyUrl}}
                        @icon="copy"
                        @label="live.obs.copy"
                      />
                    </div>
                  </div>

                  <div class="live-obs-stream-modal__field">
                    <label
                      class="live-obs-stream-modal__label"
                      for="live-obs-stream-key"
                    >
                      {{this.secretLabel}}
                    </label>
                    <div class="live-obs-stream-modal__input-row">
                      <input
                        class="live-obs-stream-modal__input"
                        id="live-obs-stream-key"
                        readonly
                        type={{if this.revealKey "text" "password"}}
                        value={{this.ingress.streamKey}}
                      />
                      <DButton
                        class="btn-default live-obs-stream-modal__toggle-key"
                        @action={{this.toggleRevealKey}}
                        @icon={{if this.revealKey "eye-slash" "eye"}}
                        @translatedAriaLabel={{this.revealLabel}}
                        @translatedTitle={{this.revealLabel}}
                      />
                      <DButton
                        class="btn-default live-obs-stream-modal__copy-key"
                        @action={{this.copyKey}}
                        @icon="copy"
                        @label="live.obs.copy"
                      />
                    </div>
                  </div>

                  <p class="live-obs-stream-modal__instructions">
                    {{this.instructions}}
                  </p>
                </div>
              </tabs.Tab>

              <tabs.Tab @key="encoding" @label={{i18n "live.obs.tab_encoding"}}>
                <div
                  class="live-obs-stream-modal__panel live-obs-stream-modal__encoding"
                >
                  <p class="live-obs-stream-modal__encoding-intro">
                    {{this.encodingIntro}}
                  </p>
                  <p class="live-obs-stream-modal__encoding-path">
                    {{i18n "live.obs.encoding.obs_path"}}
                  </p>
                  <dl class="live-obs-stream-modal__settings">
                    {{#each this.encodingSettings as |setting|}}
                      <div
                        class="live-obs-stream-modal__setting"
                        data-setting={{setting.key}}
                      >
                        <dt class="live-obs-stream-modal__setting-name">
                          {{setting.label}}
                        </dt>
                        <dd class="live-obs-stream-modal__setting-value">
                          {{setting.value}}
                        </dd>
                      </div>
                    {{/each}}
                  </dl>
                  <p class="live-obs-stream-modal__encoding-note">
                    {{i18n "live.obs.encoding.mic_note"}}
                  </p>
                </div>
              </tabs.Tab>
            </DTabs>
          {{/if}}
        </DConditionalLoadingSpinner>
      </:body>

      <:footer>
        {{#if this.ingress}}
          <DButton
            class="btn-danger live-obs-stream-modal__stop"
            @action={{this.stopStream}}
            @disabled={{this.stopping}}
            @icon="stop"
            @translatedLabel={{this.stopLabel}}
          />
        {{/if}}
        <DButton
          class="btn-default live-obs-stream-modal__close"
          @action={{@closeModal}}
          @label="live.obs.close"
        />
      </:footer>
    </DModal>
  </template>
}
