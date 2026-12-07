import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { modifier } from "ember-modifier";
import { getURLWithCDN } from "discourse/lib/get-url";
import { isAudio, isImage, isVideo } from "discourse/lib/uploads";
import DButton from "discourse/ui-kit/d-button";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";
import ChatAudioPlayer from "discourse/plugins/chat/discourse/components/chat-audio-player";
import { isSupportedAudioWaveform } from "discourse/plugins/chat/discourse/lib/audio-waveform";

export default class ChatComposerUpload extends Component {
  @service capabilities;

  registerPreview = modifier((element) =>
    this.args.registerPreview?.({
      type: this.isVideo ? "video" : "image",
      element,
      alt: this.fileName,
    })
  );

  #localPreviewUrl = null;
  #localDurationMs;
  #localWaveform;
  #localWaveformVersion;
  @tracked _previewFailed = false;

  constructor() {
    super(...arguments);

    const data = this.args.upload?.data;
    if (
      !this.args.isDone &&
      data instanceof Blob &&
      (this.isMedia || isAudio(this.fileName))
    ) {
      this.#localPreviewUrl = URL.createObjectURL(data);
      this.#localDurationMs = this.args.meta?.audio_duration_ms;
      if (this.args.meta?.audio_waveform) {
        this.#localWaveformVersion = this.args.meta.audio_waveform_version;
        this.#localWaveform = Array.from(
          atob(this.args.meta.audio_waveform),
          (char) => char.charCodeAt(0)
        );
      }
    }
  }

  willDestroy() {
    super.willDestroy(...arguments);

    if (this.#localPreviewUrl) {
      URL.revokeObjectURL(this.#localPreviewUrl);
    }
  }

  get isUploading() {
    return !this.args.isDone;
  }

  get fileName() {
    return this.args.isDone
      ? this.args.upload.original_filename
      : this.args.upload.fileName;
  }

  get hasAudioPreview() {
    return (
      isAudio(this.fileName) && (this.#localPreviewUrl || this.args.isDone)
    );
  }

  get durationMs() {
    return this.args.upload.audio_duration_ms ?? this.#localDurationMs;
  }

  get waveform() {
    return this.args.upload.audio_waveform ?? this.#localWaveform;
  }

  get waveformVersion() {
    return (
      this.args.upload.audio_waveform_version ?? this.#localWaveformVersion
    );
  }

  get isRecordedAudio() {
    return (
      this.hasAudioPreview &&
      (this.args.isRecording ||
        this.durationMs > 0 ||
        isSupportedAudioWaveform(this.waveform, this.waveformVersion))
    );
  }

  get isImage() {
    return isImage(this.fileName);
  }

  get isVideo() {
    return isVideo(this.fileName);
  }

  get isMedia() {
    return this.isImage || this.isVideo;
  }

  get previewSrc() {
    return this.#localPreviewUrl ?? getURLWithCDN(this.args.upload?.url);
  }

  get previewVideoSrc() {
    const url =
      this.#localPreviewUrl ??
      getURLWithCDN(
        this.args.upload?.optimized_video?.url ?? this.args.upload?.url
      );

    // Safari only paints the first frame when a time fragment is set
    return this.capabilities.isIOS || this.capabilities.isSafari
      ? `${url}#t=0.001`
      : url;
  }

  get hasPreview() {
    return (
      this.isMedia &&
      !this._previewFailed &&
      Boolean(this.args.isDone || this.#localPreviewUrl)
    );
  }

  // files the browser cannot decode (e.g. HEIC outside Safari) fall back to the icon
  @action
  handlePreviewError() {
    this._previewFailed = true;
  }

  <template>
    {{#if @upload}}
      <div
        class={{dConcatClass
          "chat-composer-upload"
          (if this.isImage "chat-composer-upload--image")
          (if (isAudio this.fileName) "--audio")
          (if this.hasAudioPreview "--audio-preview")
          (if this.isRecordedAudio "--voice-draft")
          (if this.isVideo "chat-composer-upload--video")
          (if this.hasPreview "chat-composer-upload--with-preview")
          (unless @isDone "chat-composer-upload--in-progress")
        }}
      >
        {{#if this.hasPreview}}
          <DButton
            class="btn-transparent preview chat-composer-upload__preview-btn"
            @action={{@onPreview}}
            @translatedAriaLabel={{i18n
              "chat.preview_upload"
              filename=this.fileName
            }}
          >
            {{#if this.isImage}}
              <img
                alt=""
                class="preview-img"
                src={{this.previewSrc}}
                {{on "error" this.handlePreviewError}}
                {{this.registerPreview}}
              />
            {{else}}
              <video
                class="preview-video"
                muted
                playsinline
                preload="metadata"
                src={{this.previewVideoSrc}}
                {{on "error" this.handlePreviewError}}
                {{this.registerPreview}}
              ></video>
            {{/if}}
          </DButton>
          {{#if this.isVideo}}
            {{dIcon "play" class="preview-video__badge"}}
          {{/if}}
        {{else}}
          <div class="preview">
            {{#if this.isImage}}
              {{dIcon "far-image"}}
            {{else if this.isVideo}}
              {{dIcon "file-video"}}
            {{else if (isAudio this.fileName)}}
              {{#if this.hasAudioPreview}}
                <ChatAudioPlayer
                  @draftPreview={{this.isRecordedAudio}}
                  @durationMs={{this.durationMs}}
                  @shortPath={{@upload.short_path}}
                  @src={{this.previewSrc}}
                  @waveform={{this.waveform}}
                  @waveformVersion={{this.waveformVersion}}
                />
              {{else}}
                {{dIcon "file-audio"}}
              {{/if}}
            {{else}}
              {{dIcon "file-lines"}}
            {{/if}}
          </div>
        {{/if}}

        {{#if this.isRecordedAudio}}
          {{#if @onRetry}}
            <DButton
              class="btn-flat chat-composer-upload__retry"
              @action={{@onRetry}}
              @label="chat.voice_recorder.retry"
            />
          {{else if this.isUploading}}
            <progress
              aria-label={{i18n "uploading"}}
              class="upload-progress chat-composer-upload__voice-progress"
              max="100"
              value={{@upload.progress}}
            ></progress>
          {{/if}}
        {{else}}
          <span class="data">
            {{#unless this.hasPreview}}
              <div class="top-data">
                <span class="file-name">{{this.fileName}}</span>
              </div>
            {{/unless}}

            <div class="bottom-data">
              {{#if @isDone}}
                {{#unless this.isMedia}}
                  <span class="extension-pill">{{@upload.extension}}</span>
                {{/unless}}
              {{else}}
                {{#unless this.hasPreview}}
                  {{#if @upload.processing}}
                    <span class="processing">{{i18n "processing"}}</span>
                  {{else}}
                    <span class="uploading">{{i18n "uploading"}}</span>
                  {{/if}}
                {{/unless}}

                <progress
                  class="upload-progress"
                  id="file"
                  max="100"
                  value={{@upload.progress}}
                ></progress>
              {{/if}}
            </div>
          </span>
        {{/if}}

        <DButton
          class={{if
            this.isRecordedAudio
            "btn-transparent chat-composer-upload__discard"
            "btn-flat chat-composer-upload__remove-btn"
          }}
          @action={{@onCancel}}
          @icon={{if this.isRecordedAudio "trash-can" "xmark"}}
          @title="chat.remove_upload"
        />
      </div>
    {{/if}}
  </template>
}
