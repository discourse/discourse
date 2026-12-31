import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import PluginOutlet from "discourse/components/plugin-outlet";
import DMenu from "discourse/float-kit/components/d-menu";
import lazyHash from "discourse/helpers/lazy-hash";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DButton from "discourse/ui-kit/d-button";
import DComboButton from "discourse/ui-kit/d-combo-button";
import DDropdownMenu from "discourse/ui-kit/d-dropdown-menu";
import DShortcut from "discourse/ui-kit/d-shortcut";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import DSelect from "discourse/ui-kit/select/d-select";
import { i18n } from "discourse-i18n";
import {
  isAiMode,
  NOISE_SUPPRESSION_MODES,
} from "../../lib/live/audio-processing.js";
import {
  enumerateAudioDevices,
  enumerateVideoDevices,
  outputSelectionSupported,
  SYSTEM_DEFAULT_DEVICE_ID,
} from "../../lib/live/media-devices.js";
import { prefetchEngineAssets } from "../../lib/live/noise-suppression.js";
import {
  engineForMode,
  noiseSuppressionModeLabel,
  noiseSuppressionModeOption,
} from "../../lib/live/ns-engines.js";
import { queuePosition } from "../../lib/live/speak-queue.js";
import LiveCaptionSettingsModal from "../modal/live-caption-settings.gjs";
import LiveObsStreamModal from "../modal/live-obs-stream.gjs";
import LiveVideoSettingsModal from "../modal/live-video-settings.gjs";
import LiveVoiceSettingsModal from "../modal/live-voice-settings.gjs";
import LiveCallSubmenu from "./call-submenu.gjs";
import SelectLiveDevice from "./select-live-device.gjs";

const AUDIO_MENU = "live-audio-menu";
const VIDEO_MENU = "live-video-menu";
const SUBMENU = "live-call-submenu";

// The audio/video capture controls shared by the room page and the persistent
// call widget: mic and camera "combo" buttons (a toggle plus a caret opening
// device pickers and settings), plus the deafen and screen-share buttons.
//
// Hosts render this inside their own `__controls` footer and append their
// context-specific tail (overflow menu, leave button, etc.) as siblings.
export default class LiveCallControls extends Component {
  @service currentUser;
  @service dialog;
  @service menu;
  @service modal;
  @service liveWebrtc;
  @service siteSettings;

  @tracked audioInputDevices = [];
  @tracked audioOutputDevices = [];
  @tracked videoInputDevices = [];
  @tracked recordingPending = false;
  @tracked audioInputWithheld = false;
  @tracked audioOutputWithheld = false;
  @tracked videoInputWithheld = false;

  /** Settle at the first listing of each kind, so a select asked before it waits instead of reading an empty list. */
  #audioListing = Promise.withResolvers();
  #videoListing = Promise.withResolvers();

  #onDeviceChange = () => {
    this.#listAudioDevices();
    this.loadVideoDevices();
  };
  @tracked _audioDevicesListed = false;

  @tracked _videoDevicesListed = false;

  constructor() {
    super(...arguments);
    navigator.mediaDevices?.addEventListener?.(
      "devicechange",
      this.#onDeviceChange
    );
  }

  willDestroy() {
    super.willDestroy(...arguments);
    navigator.mediaDevices?.removeEventListener?.(
      "devicechange",
      this.#onDeviceChange
    );
  }

  get room() {
    return this.args.room;
  }

  get inputDeviceChoices() {
    return this._audioDevicesListed
      ? this.audioInputDevices
      : this.#audioListing.promise.then(() => this.audioInputDevices);
  }

  get outputDeviceChoices() {
    return this._audioDevicesListed
      ? this.audioOutputDevices
      : this.#audioListing.promise.then(() => this.audioOutputDevices);
  }

  get cameraChoices() {
    return this._videoDevicesListed
      ? this.videoInputDevices
      : this.#videoListing.promise.then(() => this.videoInputDevices);
  }

  get videoAllowed() {
    return this.liveWebrtc.videoAllowedIn(this.room);
  }

  get screenShareAllowed() {
    return this.liveWebrtc.screenShareAllowedIn(this.room);
  }

  get cameraActive() {
    return (
      this.liveWebrtc.localCameraActive ??
      this.liveWebrtc.localVideoKind === "camera"
    );
  }

  get screenShareActive() {
    return (
      this.liveWebrtc.localScreenActive ??
      this.liveWebrtc.localVideoKind === "screen"
    );
  }

  get keepCameraWhileScreenSharing() {
    return this.liveWebrtc.keepCameraWhileScreenSharing ?? true;
  }

  get cameraDisabled() {
    return (
      !this.cameraActive && !this.liveWebrtc.canPublishCamera(this.room?.id)
    );
  }

  get cameraShortcutEnabled() {
    return (
      this.liveWebrtc.canToggleCamera &&
      Number(this.liveWebrtc.activeRoomId) === Number(this.room?.id)
    );
  }

  get screenShareDisabled() {
    return (
      !this.screenShareActive &&
      !this.liveWebrtc.canPublishScreen(this.room?.id)
    );
  }

  get showScreenShare() {
    return this.screenShareAllowed && this.liveWebrtc.screenShareSupported;
  }

  get showObsIngress() {
    return !!(
      this.liveWebrtc.ingressAllowedIn?.(this.room) &&
      this.liveWebrtc.isLivekitRoom?.(this.room?.id)
    );
  }

  get obsIngressActive() {
    return !!this.liveWebrtc.isObsActiveIn?.(this.room?.id);
  }

  get obsIngressDisabled() {
    return (
      !this.obsIngressActive &&
      !this.liveWebrtc.canUseObsIngress?.(this.room?.id)
    );
  }

  get obsIngressTitle() {
    return this.obsIngressActive
      ? i18n("live.obs.manage_stream")
      : i18n("live.obs.start_stream");
  }

  get #ownParticipant() {
    return (this.room?.active_participants || []).find(
      (participant) => Number(participant?.id) === this.currentUser?.id
    );
  }

  get isStageListener() {
    if (this.room?.room_type !== "stage") {
      return false;
    }
    const role = this.#ownParticipant?.role;
    return !!this.#ownParticipant && role !== "moderator" && role !== "speaker";
  }

  get canStepDown() {
    return (
      this.room?.room_type === "stage" &&
      this.#ownParticipant?.role === "speaker" &&
      !this.currentUser?.admin &&
      Number(this.room.creator_id) !== Number(this.currentUser?.id)
    );
  }

  get speakRequestsDisabled() {
    return this.room?.speak_requests_enabled === false;
  }

  get raiseHandDisabled() {
    return !this.handRaisedAt && this.speakRequestsDisabled;
  }

  get handRaisedAt() {
    return this.#ownParticipant?.hand_raised_at;
  }

  get handRaisedPosition() {
    if (!this.handRaisedAt) {
      return null;
    }
    return queuePosition(this.room, this.currentUser?.id);
  }

  get raiseHandTitle() {
    if (!this.handRaisedAt) {
      return this.speakRequestsDisabled
        ? i18n("live.stage.requests_paused_hint")
        : i18n("live.stage.raise_hand");
    }

    const position = this.handRaisedPosition;
    const lowerHand = i18n("live.stage.lower_hand");
    return position
      ? `${lowerHand} — ${i18n("live.stage.queue_position", { position })}`
      : lowerHand;
  }

  get noiseSuppressionOn() {
    return this.liveWebrtc.noiseSuppressionState === "on";
  }

  get noiseSuppressionModeOptions() {
    return NOISE_SUPPRESSION_MODES.map(noiseSuppressionModeOption);
  }

  get noiseSuppressionStarting() {
    return this.liveWebrtc.noiseSuppressionState === "starting";
  }

  // Standard (native) suppression is the browser default everywhere, so
  // only the AI mode earns an indicator.
  get showNoiseSuppressionBadge() {
    return (
      this.liveWebrtc.audioEnabled &&
      isAiMode(this.liveWebrtc.noiseSuppressionMode) &&
      this.liveWebrtc.noiseSuppressionState !== "off"
    );
  }

  get currentNoiseSuppressionModeName() {
    return noiseSuppressionModeLabel(this.liveWebrtc.noiseSuppressionMode);
  }

  get cameraTitle() {
    return this.cameraActive
      ? i18n("live.video.camera_off")
      : i18n("live.video.camera_on");
  }

  get screenShareTitle() {
    return this.screenShareActive
      ? i18n("live.video.screen_share_stop")
      : i18n("live.video.screen_share_start");
  }

  get subtitlesAvailable() {
    return this.liveWebrtc.subtitlesAvailable;
  }

  get captionsTitle() {
    return this.liveWebrtc.subtitlesEnabled
      ? i18n("live.caption_settings.turn_off")
      : i18n("live.caption_settings.turn_on");
  }

  get transcribing() {
    return this.liveWebrtc.isTranscribingRoom(this.room?.id);
  }

  get transcriptToggleTitle() {
    return this.transcribing
      ? i18n("live.transcript.stop")
      : i18n("live.transcript.start");
  }

  get transcriptDraftable() {
    return (
      this.liveWebrtc.transcriptEntries?.length > 0 &&
      Number(this.liveWebrtc.transcriptEntriesRoomId) === Number(this.room?.id)
    );
  }

  get transcriptDraftLabel() {
    return this.transcribing
      ? i18n("live.transcript.stop_and_open")
      : i18n("live.transcript.draft_topic");
  }

  get deafenTitle() {
    return this.liveWebrtc.deafened
      ? i18n("live.room.deafen_off")
      : i18n("live.room.deafen_on");
  }

  get audioOutputSupported() {
    return outputSelectionSupported();
  }

  get canRecord() {
    return (
      this.room?.can_manage &&
      this.siteSettings.live_livekit_recording_enabled &&
      this.liveWebrtc.isLivekitRoom(this.room?.id)
    );
  }

  get recordingActive() {
    return !!this.room?.recording;
  }

  get recordTitle() {
    return this.recordingActive
      ? i18n("live.room.recording_stop")
      : i18n("live.room.recording_start");
  }

  get currentInputDeviceName() {
    return this.audioInputDevices.find(
      (device) => device.id === this.liveWebrtc.inputDeviceId
    )?.name;
  }

  get currentOutputDeviceName() {
    return this.audioOutputDevices.find(
      (device) => device.id === this.liveWebrtc.outputDeviceId
    )?.name;
  }

  get currentVideoDeviceName() {
    return this.videoInputDevices.find(
      (device) => device.id === this.liveWebrtc.videoInputDeviceId
    )?.name;
  }

  @action
  micTitleFor(shortcutLabel) {
    if (this.liveWebrtc.pttEnabled) {
      return i18n("live.ptt.controlled_by_ptt");
    }
    const base = this.liveWebrtc.audioEnabled
      ? i18n("live.room.mic_on")
      : i18n("live.room.mic_off");
    const title = shortcutLabel ? `${base} (${shortcutLabel})` : base;
    if (this.showNoiseSuppressionBadge && this.noiseSuppressionOn) {
      return `${title} — ${i18n("live.room.noise_suppression_active")}`;
    }
    return title;
  }

  @action
  toggleMute() {
    this.liveWebrtc.toggleMute();
  }

  @action
  toggleDeafen() {
    this.liveWebrtc.toggleDeafen();
  }

  @action
  cameraTitleFor(shortcutLabel) {
    return shortcutLabel
      ? `${this.cameraTitle} (${shortcutLabel})`
      : this.cameraTitle;
  }

  @action
  toggleCamera() {
    this.liveWebrtc.toggleCamera();
  }

  @action
  toggleKeepCameraWhileScreenSharing() {
    this.liveWebrtc.toggleKeepCameraWhileScreenSharing?.();
  }

  @action
  toggleScreenShare() {
    this.liveWebrtc.toggleScreenShare();
  }

  @action
  openObsStreamModal() {
    this.modal.show(LiveObsStreamModal, { model: { room: this.room } });
  }

  @action
  toggleSubtitles() {
    this.liveWebrtc.toggleSubtitles();
  }

  @action
  toggleTranscript(closeMenu) {
    closeMenu?.();
    this.liveWebrtc.toggleTranscriptRecording(this.room.id);
  }

  @action
  draftTranscriptTopic(closeMenu) {
    closeMenu?.();
    this.liveWebrtc.openTranscriptDraft();
  }

  @action
  async openCaptionSettings(closeMenu) {
    await closeMenu?.();
    this.modal.show(LiveCaptionSettingsModal);
  }

  @action
  async toggleRaiseHand() {
    try {
      await ajax(`/live/rooms/${this.room.id}/request_to_speak`, {
        type: this.handRaisedAt ? "DELETE" : "POST",
        data: {
          participant_session_id: this.liveWebrtc.participantSessionIdFor(
            this.room.id
          ),
        },
      });
    } catch (error) {
      popupAjaxError(error);
    }
  }

  @action
  async stepDown() {
    await this.liveWebrtc.stepDownFromStage(this.room.id);
  }

  @action
  toggleRecording() {
    const stopping = this.recordingActive;

    this.dialog.yesNoConfirm({
      message: stopping
        ? i18n("live.room.recording_stop_confirm")
        : i18n("live.room.recording_confirm"),
      didConfirm: async () => {
        this.recordingPending = true;
        try {
          // The room-wide "recording" broadcast flips the button and shows
          // the indicator; no local state to update here.
          await ajax(`/live/rooms/${this.room.id}/recording`, {
            type: stopping ? "DELETE" : "POST",
          });
        } catch (error) {
          popupAjaxError(error);
        } finally {
          this.recordingPending = false;
        }
      },
    });
  }

  @action
  async openVoiceSettings(closeMenu) {
    await closeMenu?.();
    this.modal.show(LiveVoiceSettingsModal);
  }

  @action
  async openVideoSettings(closeMenu) {
    await closeMenu?.();
    this.modal.show(LiveVideoSettingsModal);
  }

  @action
  pickNoiseSuppressionMode(mode) {
    this.liveWebrtc.setNoiseSuppressionMode(mode);
  }

  @action
  openNoiseSuppressionMenu(_actionArg, event) {
    this.#openSubmenu(
      event,
      AUDIO_MENU,
      () =>
        NOISE_SUPPRESSION_MODES.map((mode) => ({
          id: mode,
          label: noiseSuppressionModeLabel(mode),
          selected: mode === this.liveWebrtc.noiseSuppressionMode,
        })),
      (mode) => this.liveWebrtc.setNoiseSuppressionMode(mode)
    );
  }

  @action
  async loadAudioDevices() {
    // If the persisted mode is an AI engine, warming its assets makes the
    // next enable (rejoin, unmute) near-instant.
    const engine = engineForMode(this.liveWebrtc.noiseSuppressionMode);
    if (engine) {
      prefetchEngineAssets(engine).catch(() => {});
    }
    await this.#listAudioDevices();
  }

  @action
  async loadVideoDevices() {
    const { inputs, withheld } = await enumerateVideoDevices();
    if (this.isDestroying) {
      return;
    }
    this.videoInputDevices = [this.#systemDefaultDevice(), ...inputs];
    this.videoInputWithheld = withheld;
    this._videoDevicesListed = true;
    this.#videoListing.resolve();
  }

  @action
  pickInputDevice(deviceId) {
    this.liveWebrtc.setInputDevice(deviceId);
  }

  @action
  pickOutputDevice(deviceId) {
    this.liveWebrtc.setOutputDevice(deviceId);
  }

  @action
  pickCamera(deviceId) {
    this.liveWebrtc.setVideoInputDevice(deviceId);
  }

  @action
  openInputDeviceMenu(_actionArg, event) {
    this.#openSubmenu(
      event,
      AUDIO_MENU,
      () =>
        this.#deviceItems(
          this.audioInputDevices,
          this.liveWebrtc.inputDeviceId
        ),
      (id) => this.liveWebrtc.setInputDevice(id)
    );
  }

  @action
  openOutputDeviceMenu(_actionArg, event) {
    this.#openSubmenu(
      event,
      AUDIO_MENU,
      () =>
        this.#deviceItems(
          this.audioOutputDevices,
          this.liveWebrtc.outputDeviceId
        ),
      (id) => this.liveWebrtc.setOutputDevice(id)
    );
  }

  @action
  openCameraMenu(_actionArg, event) {
    this.#openSubmenu(
      event,
      VIDEO_MENU,
      () =>
        this.#deviceItems(
          this.videoInputDevices,
          this.liveWebrtc.videoInputDeviceId
        ),
      (id) => this.liveWebrtc.setVideoInputDevice(id)
    );
  }

  async #listAudioDevices() {
    const { inputs, outputs, inputsWithheld, outputsWithheld } =
      await enumerateAudioDevices();
    if (this.isDestroying) {
      return;
    }
    const defaultDevice = this.#systemDefaultDevice();
    this.audioInputDevices = [defaultDevice, ...inputs];
    this.audioOutputDevices = [defaultDevice, ...outputs];
    this.audioInputWithheld = inputsWithheld;
    this.audioOutputWithheld = outputsWithheld;
    this._audioDevicesListed = true;
    this.#audioListing.resolve();
  }

  #systemDefaultDevice() {
    return {
      id: SYSTEM_DEFAULT_DEVICE_ID,
      name: i18n("live.devices.system_default"),
    };
  }

  // Opened programmatically (not a nested <DMenu>) so the trigger stays a
  // normal full-width menu item, matching core's channel context menu.
  #openSubmenu(event, parentMenu, itemsFor, onSelect) {
    // Anchor to the row button, not the clicked icon/label, so the submenu
    // opens flush to the row's right edge.
    const anchor = event.target.closest(".btn") ?? event.target;
    this.menu.show(anchor, {
      identifier: SUBMENU,
      groupIdentifier: SUBMENU,
      component: LiveCallSubmenu,
      placement: "right-start",
      offset: { mainAxis: 8, crossAxis: -5 },
      modalForMobile: true,
      data: {
        // Read on each render, so an open submenu follows device changes.
        get items() {
          return itemsFor();
        },
        onSelect: (id) => {
          onSelect(id);
          this.menu.close(parentMenu);
        },
      },
    });
  }

  #deviceItems(devices, currentId) {
    return devices.map((device) => ({
      id: device.id,
      label: device.name,
      selected: device.id === currentId,
    }));
  }

  <template>
    {{#unless this.isStageListener}}
      <DComboButton
        class="live-call-controls__combo live-call-controls__mic-combo"
        @btnTypeClass="btn-default"
        @hasMenu={{true}}
        as |combo|
      >
        <DShortcut
          @keys={{unless this.liveWebrtc.pttEnabled "mod+d"}}
          as |shortcut|
        >
          <combo.Button
            aria-keyshortcuts={{shortcut.aria}}
            class={{dConcatClass
              "live-call-controls__combo-main"
              (if this.liveWebrtc.audioEnabled "" "--off")
            }}
            @action={{this.toggleMute}}
            @disabled={{this.liveWebrtc.pttEnabled}}
            @icon={{if
              this.liveWebrtc.audioEnabled
              "microphone"
              "microphone-slash"
            }}
            @translatedTitle={{this.micTitleFor shortcut.label}}
          >
            {{#if this.showNoiseSuppressionBadge}}
              <span
                aria-hidden="true"
                class={{dConcatClass
                  "live-call-controls__ns-badge"
                  (if this.noiseSuppressionStarting "--starting")
                }}
              >
                {{dIcon "discourse-sparkles"}}
              </span>
            {{/if}}
          </combo.Button>
        </DShortcut>
        <combo.Menu
          class="live-call-controls__combo-caret"
          @ariaLabel={{i18n "live.room.audio_options"}}
          @icon="angle-down"
          @identifier="live-audio-menu"
          @onShow={{this.loadAudioDevices}}
          @placement="top-end"
          @title={{i18n "live.room.audio_options"}}
          as |audioMenu|
        >
          <DDropdownMenu as |dropdown|>
            {{! TODO (select-kit-replacement-cleanup) }}
            {{#if this.siteSettings.enable_new_select_controls}}
              <dropdown.item>
                <SelectLiveDevice
                  class="live-call-menu__input-select"
                  @caption={{i18n "live.voice_settings.input_audio"}}
                  @devices={{this.inputDeviceChoices}}
                  @icon="microphone"
                  @kind="audioinput"
                  @menuItem={{true}}
                  @onChange={{this.pickInputDevice}}
                  @value={{this.liveWebrtc.inputDeviceId}}
                  @withheld={{this.audioInputWithheld}}
                />
              </dropdown.item>
            {{else}}
              <dropdown.item>
                <DButton
                  class="btn-transparent live-call-menu__device-row"
                  @action={{this.openInputDeviceMenu}}
                  @forwardEvent={{true}}
                  @icon="microphone"
                  @label="live.voice_settings.input_audio"
                  @suffixIcon="angle-right"
                >
                  {{#if this.currentInputDeviceName}}
                    <span class="live-call-menu__current-device">
                      {{this.currentInputDeviceName}}
                    </span>
                  {{/if}}
                </DButton>
              </dropdown.item>
            {{/if}}
            {{#if this.audioOutputSupported}}
              {{! TODO (select-kit-replacement-cleanup) }}
              {{#if this.siteSettings.enable_new_select_controls}}
                <dropdown.item>
                  <SelectLiveDevice
                    class="live-call-menu__output-select"
                    @caption={{i18n "live.voice_settings.output_audio"}}
                    @devices={{this.outputDeviceChoices}}
                    @icon="volume-high"
                    @kind="audiooutput"
                    @menuItem={{true}}
                    @onChange={{this.pickOutputDevice}}
                    @value={{this.liveWebrtc.outputDeviceId}}
                    @withheld={{this.audioOutputWithheld}}
                  />
                </dropdown.item>
              {{else}}
                <dropdown.item>
                  <DButton
                    class="btn-transparent live-call-menu__device-row"
                    @action={{this.openOutputDeviceMenu}}
                    @forwardEvent={{true}}
                    @icon="volume-high"
                    @label="live.voice_settings.output_audio"
                    @suffixIcon="angle-right"
                  >
                    {{#if this.currentOutputDeviceName}}
                      <span class="live-call-menu__current-device">
                        {{this.currentOutputDeviceName}}
                      </span>
                    {{/if}}
                  </DButton>
                </dropdown.item>
              {{/if}}
            {{/if}}
            <dropdown.divider />
            {{! TODO (select-kit-replacement-cleanup) }}
            {{#if this.siteSettings.enable_new_select_controls}}
              <dropdown.item>
                <DSelect
                  class="live-call-menu__noise-suppression-select"
                  @clearMode="never"
                  @descriptionField="description"
                  @disabled={{this.noiseSuppressionStarting}}
                  @icon="discourse-sparkles"
                  @menuItem={{true}}
                  @onChange={{this.pickNoiseSuppressionMode}}
                  @options={{this.noiseSuppressionModeOptions}}
                  @texts={{hash
                    caption=(i18n "live.voice_settings.noise_suppression")
                  }}
                  @value={{this.liveWebrtc.noiseSuppressionMode}}
                  @variant="static"
                />
              </dropdown.item>
            {{else}}
              <dropdown.item>
                <DButton
                  class="btn-transparent live-call-menu__device-row live-call-menu__noise-suppression"
                  @action={{this.openNoiseSuppressionMenu}}
                  @disabled={{this.noiseSuppressionStarting}}
                  @forwardEvent={{true}}
                  @icon="discourse-sparkles"
                  @label="live.voice_settings.noise_suppression"
                  @suffixIcon="angle-right"
                >
                  <span class="live-call-menu__current-device">
                    {{this.currentNoiseSuppressionModeName}}
                  </span>
                </DButton>
              </dropdown.item>
            {{/if}}
            <dropdown.divider />
            <dropdown.item>
              <DButton
                class="btn-transparent"
                @action={{fn this.openVoiceSettings audioMenu.close}}
                @icon="sliders"
                @label="live.voice_settings.audio_settings"
              />
            </dropdown.item>
          </DDropdownMenu>
        </combo.Menu>
      </DComboButton>
    {{/unless}}
    {{#if this.isStageListener}}
      <DMenu
        @ariaLabel={{i18n "live.room.audio_options"}}
        @icon="volume-high"
        @identifier="live-audio-menu"
        @onShow={{this.loadAudioDevices}}
        @placement="top-end"
        @title={{i18n "live.room.audio_options"}}
        @triggerClass="btn-default live-call-controls__listener-audio"
      >
        <:content as |audioMenu|>
          <DDropdownMenu as |dropdown|>
            {{#if this.audioOutputSupported}}
              {{! TODO (select-kit-replacement-cleanup) }}
              {{#if this.siteSettings.enable_new_select_controls}}
                <dropdown.item>
                  <SelectLiveDevice
                    class="live-call-menu__output-select"
                    @caption={{i18n "live.voice_settings.output_audio"}}
                    @devices={{this.outputDeviceChoices}}
                    @icon="volume-high"
                    @kind="audiooutput"
                    @menuItem={{true}}
                    @onChange={{this.pickOutputDevice}}
                    @value={{this.liveWebrtc.outputDeviceId}}
                    @withheld={{this.audioOutputWithheld}}
                  />
                </dropdown.item>
              {{else}}
                <dropdown.item>
                  <DButton
                    class="btn-transparent live-call-menu__device-row"
                    @action={{this.openOutputDeviceMenu}}
                    @forwardEvent={{true}}
                    @icon="volume-high"
                    @label="live.voice_settings.output_audio"
                    @suffixIcon="angle-right"
                  >
                    {{#if this.currentOutputDeviceName}}
                      <span class="live-call-menu__current-device">
                        {{this.currentOutputDeviceName}}
                      </span>
                    {{/if}}
                  </DButton>
                </dropdown.item>
              {{/if}}
            {{/if}}
            <dropdown.item>
              <DButton
                class="btn-transparent"
                @action={{fn this.openVoiceSettings audioMenu.close}}
                @icon="sliders"
                @label="live.voice_settings.audio_settings"
              />
            </dropdown.item>
          </DDropdownMenu>
        </:content>
      </DMenu>
      <DButton
        class={{dConcatClass
          "btn-default live-call-controls__raise-hand"
          (if this.handRaisedAt "--active")
        }}
        @action={{this.toggleRaiseHand}}
        @disabled={{this.raiseHandDisabled}}
        @icon="hand"
        @translatedTitle={{this.raiseHandTitle}}
      >
        {{#if this.handRaisedPosition}}
          <span class="live-call-controls__queue-badge">{{i18n
              "live.stage.queue_position_badge"
              position=this.handRaisedPosition
            }}</span>
        {{/if}}
      </DButton>
    {{/if}}
    {{#if this.canStepDown}}
      <DButton
        class="btn-default live-call-controls__step-down"
        @action={{this.stepDown}}
        @icon="ear-listen"
        @title="live.stage.step_down"
      />
    {{/if}}
    {{#if this.videoAllowed}}
      <DComboButton
        class="live-call-controls__combo"
        @btnTypeClass="btn-default"
        @hasMenu={{true}}
        as |combo|
      >
        <DShortcut
          @keys={{if this.cameraShortcutEnabled "mod+e"}}
          as |shortcut|
        >
          <combo.Button
            aria-keyshortcuts={{shortcut.aria}}
            class={{dConcatClass
              "live-call-controls__combo-main"
              (if this.cameraActive "--active")
            }}
            @action={{this.toggleCamera}}
            @disabled={{this.cameraDisabled}}
            @icon={{if this.cameraActive "video" "video-slash"}}
            @translatedAriaLabel={{this.cameraTitle}}
            @translatedTitle={{this.cameraTitleFor shortcut.label}}
          />
        </DShortcut>
        <combo.Menu
          class="live-call-controls__combo-caret"
          @ariaLabel={{i18n "live.room.video_options"}}
          @icon="angle-down"
          @identifier="live-video-menu"
          @onShow={{this.loadVideoDevices}}
          @placement="top-end"
          @title={{i18n "live.room.video_options"}}
          as |videoMenu|
        >
          <DDropdownMenu as |dropdown|>
            {{! TODO (select-kit-replacement-cleanup) }}
            {{#if this.siteSettings.enable_new_select_controls}}
              <dropdown.item>
                <SelectLiveDevice
                  class="live-call-menu__camera-select"
                  @caption={{i18n "live.video_settings.camera"}}
                  @devices={{this.cameraChoices}}
                  @icon="video"
                  @kind="videoinput"
                  @menuItem={{true}}
                  @onChange={{this.pickCamera}}
                  @value={{this.liveWebrtc.videoInputDeviceId}}
                  @withheld={{this.videoInputWithheld}}
                />
              </dropdown.item>
            {{else}}
              <dropdown.item>
                <DButton
                  class="btn-transparent live-call-menu__device-row"
                  @action={{this.openCameraMenu}}
                  @forwardEvent={{true}}
                  @icon="video"
                  @label="live.video_settings.camera"
                  @suffixIcon="angle-right"
                >
                  {{#if this.currentVideoDeviceName}}
                    <span class="live-call-menu__current-device">
                      {{this.currentVideoDeviceName}}
                    </span>
                  {{/if}}
                </DButton>
              </dropdown.item>
            {{/if}}
            <dropdown.divider />
            {{#if this.showScreenShare}}
              <dropdown.item>
                <DButton
                  aria-checked={{if
                    this.keepCameraWhileScreenSharing
                    "true"
                    "false"
                  }}
                  class={{dConcatClass
                    "btn-transparent live-call-menu__keep-camera"
                    (if this.keepCameraWhileScreenSharing "--checked")
                  }}
                  role="checkbox"
                  @action={{this.toggleKeepCameraWhileScreenSharing}}
                  @icon={{if
                    this.keepCameraWhileScreenSharing
                    "far-square-check"
                    "far-square"
                  }}
                  @label="live.video.keep_camera_while_screen_sharing"
                />
              </dropdown.item>
            {{/if}}
            <PluginOutlet
              @name="live-video-menu-items"
              @outletArgs={{lazyHash
                room=this.room
                dropdown=dropdown
                closeMenu=videoMenu.close
              }}
            />
            <dropdown.item>
              <DButton
                class="btn-transparent"
                @action={{fn this.openVideoSettings videoMenu.close}}
                @icon="sliders"
                @label="live.video_settings.title"
              />
            </dropdown.item>
          </DDropdownMenu>
        </combo.Menu>
      </DComboButton>
      <PluginOutlet
        @name="live-call-controls-after-video"
        @outletArgs={{lazyHash room=this.room}}
      />
    {{/if}}
    <DButton
      class={{dConcatClass
        "btn-default"
        (if this.liveWebrtc.deafened "--off" "")
      }}
      @action={{this.toggleDeafen}}
      @icon={{if this.liveWebrtc.deafened "volume-xmark" "ear-listen"}}
      @translatedTitle={{this.deafenTitle}}
    />
    {{#if this.canRecord}}
      <DButton
        class={{dConcatClass
          "btn-default live-call-controls__record"
          (if this.recordingActive "--recording")
        }}
        @action={{this.toggleRecording}}
        @disabled={{this.recordingPending}}
        @icon="record-vinyl"
        @translatedTitle={{this.recordTitle}}
      />
    {{/if}}
    {{#if this.showScreenShare}}
      {{! A plain <button> on purpose: DButton defers its action via next(),
      which lands outside the click event dispatch — Firefox only allows
      getDisplayMedia during the actual dispatch, so a deferred call throws
      NotAllowedError. }}
      <button
        aria-label={{this.screenShareTitle}}
        class={{dConcatClass
          "btn btn-icon no-text btn-default"
          (if this.screenShareActive "--active")
        }}
        disabled={{this.screenShareDisabled}}
        title={{this.screenShareTitle}}
        type="button"
        {{on "click" this.toggleScreenShare}}
      >
        {{dIcon "display"}}
        <span aria-hidden="true">&#8203;</span>
      </button>
    {{/if}}
    {{#if this.showObsIngress}}
      <DButton
        class={{dConcatClass
          "btn-default live-call-controls__obs"
          (if this.obsIngressActive "--active")
        }}
        @action={{this.openObsStreamModal}}
        @disabled={{this.obsIngressDisabled}}
        @icon="tower-broadcast"
        @translatedAriaLabel={{this.obsIngressTitle}}
        @translatedTitle={{this.obsIngressTitle}}
      />
    {{/if}}
    {{#if this.subtitlesAvailable}}
      <DComboButton
        class="live-call-controls__combo live-call-controls__captions-combo"
        @btnTypeClass="btn-default"
        @hasMenu={{true}}
        as |combo|
      >
        <combo.Button
          class={{dConcatClass
            "live-call-controls__combo-main"
            (if this.liveWebrtc.subtitlesEnabled "--active")
          }}
          @action={{this.toggleSubtitles}}
          @icon={{if
            this.liveWebrtc.subtitlesEnabled
            "closed-captioning"
            "far-closed-captioning"
          }}
          @translatedAriaLabel={{this.captionsTitle}}
          @translatedTitle={{this.captionsTitle}}
        />
        <combo.Menu
          class={{dConcatClass
            "live-call-controls__combo-caret"
            (if this.transcribing "--recording")
          }}
          @ariaLabel={{i18n "live.room.captions_options"}}
          @icon="angle-down"
          @identifier="live-captions-menu"
          @modalForMobile={{true}}
          @placement="top-end"
          @title={{i18n "live.room.captions_options"}}
          as |captionsMenu|
        >
          <DDropdownMenu as |dropdown|>
            <dropdown.item>
              <DButton
                class={{dConcatClass
                  "btn-transparent live-call-controls__transcript-toggle"
                  (if this.transcribing "--recording")
                }}
                @action={{fn this.toggleTranscript captionsMenu.close}}
                @icon={{if this.transcribing "stop" "far-file-lines"}}
                @translatedLabel={{this.transcriptToggleTitle}}
              />
            </dropdown.item>
            {{#if this.transcriptDraftable}}
              <dropdown.item>
                <DButton
                  class="btn-transparent live-call-controls__transcript-draft"
                  @action={{fn this.draftTranscriptTopic captionsMenu.close}}
                  @icon="up-right-from-square"
                  @translatedLabel={{this.transcriptDraftLabel}}
                />
              </dropdown.item>
            {{/if}}
            <dropdown.divider />
            <dropdown.item>
              <DButton
                class="btn-transparent"
                @action={{fn this.openCaptionSettings captionsMenu.close}}
                @icon="sliders"
                @label="live.caption_settings.title"
              />
            </dropdown.item>
          </DDropdownMenu>
        </combo.Menu>
      </DComboButton>
    {{/if}}
  </template>
}
