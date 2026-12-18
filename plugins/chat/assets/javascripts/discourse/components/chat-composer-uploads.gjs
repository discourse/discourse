/* eslint-disable ember/no-classic-components */
import { tracked } from "@glimmer/tracking";
import Component from "@ember/component";
import { action } from "@ember/object";
import { trackedArray } from "@ember/reactive/collections";
import { service } from "@ember/service";
import { tagName } from "@ember-decorators/component";
import { removeValueFromArray } from "discourse/lib/array-tools";
import { bind } from "discourse/lib/decorators";
import { openLightbox } from "discourse/lib/lightbox";
import { cloneJSON } from "discourse/lib/object";
import { autoTrackedArray } from "discourse/lib/tracked-tools";
import { isAudio } from "discourse/lib/uploads";
import UppyUpload from "discourse/lib/uppy/uppy-upload";
import UppyMediaOptimization from "discourse/lib/uppy-media-optimization-plugin";
import { clipboardHelpers } from "discourse/lib/utilities";
import DPickFilesButton from "discourse/ui-kit/d-pick-files-button";
import ChatComposerUpload from "discourse/plugins/chat/discourse/components/chat-composer-upload";

class LocalRecording {
  @tracked uploading = false;

  constructor(file, meta) {
    this.data = file;
    this.fileName = file.name;
    this.meta = meta;
  }
}

@tagName("")
export default class ChatComposerUploads extends Component {
  @service capabilities;
  @service mediaOptimizationWorker;

  @autoTrackedArray uploads = null;

  uppyUpload = new UppyUpload(this, {
    id: "chat-composer-uploader",
    type: "chat-composer",
    useMultipartUploadsIfAvailable: true,

    uppyReady: () => {
      const uppy = this.uppyUpload.uppyWrapper.uppyInstance;
      uppy.on("file-removed", (file) => {
        const recording = this.#recordingsByFile.get(file.data);
        if (recording) {
          recording.uploading = false;
        }
      });
      uppy.on("upload-error", (file) => {
        if (file && this.#recordingsByFile.has(file.data)) {
          uppy.removeFile(file.id);
        }
      });
      if (this.siteSettings.composer_media_optimization_image_enabled) {
        this.uppyUpload.uppyWrapper.useUploadPlugin(UppyMediaOptimization, {
          optimizeFn: (data, opts) =>
            this.mediaOptimizationWorker.optimizeImage(data, opts),
          cancelFn: (fileId) => this.mediaOptimizationWorker.cancel(fileId),
          runParallel: !this.capabilities.isMobileDevice,
        });
      }

      this.uppyUpload.uppyWrapper.onPreProcessProgress((file) => {
        const inProgressUpload = this.inProgressUploads.find(
          (item) => item.id === file.id
        );
        if (!inProgressUpload?.processing) {
          inProgressUpload?.set("processing", true);
        }
      });

      this.uppyUpload.uppyWrapper.onPreProcessComplete((file) => {
        const inProgressUpload = this.inProgressUploads.find(
          (item) => item.id === file.id
        );
        inProgressUpload?.set("processing", false);
      });
    },

    uploadDone: (upload, file) => {
      const recording = this.#recordingsByFile.get(file.data);
      if (recording) {
        if (!this.draft?.localRecordings?.includes(recording)) {
          return;
        }
        removeValueFromArray(this.draft.localRecordings, recording);
        this.#audioUploadKeys.set(this.#attachmentKey(upload), file.data);
      } else if (isAudio(file.name)) {
        this.#audioUploadKeys.set(this.#attachmentKey(upload), file.id);
      }
      this.uploads.push(upload);
      this._triggerUploadsChanged();
      if (recording) {
        this.onRecordingUploaded?.(file.data);
      }
    },

    uploadDropTargetOptions: () => ({
      target: this.uploadDropZone || document.body,
    }),

    onProgressUploadsChanged: () => {
      this._triggerUploadsChanged(this.uploads, {
        inProgressUploadsCount: this.inProgressUploads?.length,
      });
    },
  });

  existingUploads = null;
  uploadDropZone = null;

  #recordingsByFile = new WeakMap();
  #previews = new WeakMap();
  #audioUploadKeys = new Map();
  _pasteTarget = null;
  _receivedUploads = null;

  get uploadTiles() {
    return [
      ...this.uploads.map((upload) => ({
        key: this.#audioUploadKeys.get(this.#attachmentKey(upload)) ?? upload,
        upload,
        done: true,
        remove: this.removeUpload,
      })),
      ...(this.draft?.localRecordings ?? []).map((recording) => ({
        key: recording.data,
        upload:
          this.inProgressUploads.find((item) => item.data === recording.data) ??
          recording,
        recording,
        failed: !recording.uploading,
        meta: recording.meta,
        remove: this.discardRecording,
      })),
      ...this.inProgressUploads
        .filter((upload) => !this.#recordingsByFile.has(upload.data))
        .map((upload) => ({
          key: upload.id,
          upload,
          meta: this.uppyUpload.uppyWrapper.uppyInstance.getFile(upload.id)
            ?.meta,
          done: false,
          remove: this.cancelUploading,
        })),
    ];
  }

  get inProgressUploads() {
    return this.uppyUpload.inProgressUploads;
  }

  get showUploadsContainer() {
    return (
      this.uploads?.length > 0 ||
      this.inProgressUploads.length > 0 ||
      this.draft?.localRecordings?.length > 0
    );
  }

  didReceiveAttrs() {
    super.didReceiveAttrs(...arguments);
    this._listenForPaste(this.composerInputEl);

    // switching editors swaps the input element; only a new draft resets uploads
    const existingUploads = this.existingUploads ?? null;
    if (this.uploads && this._receivedUploads === existingUploads) {
      return;
    }
    this._receivedUploads = existingUploads;

    if (this.inProgressUploads?.length > 0) {
      this.uppyUpload.cancelAllUploads();
    }

    this.uploads = this.existingUploads ? cloneJSON(this.existingUploads) : [];
    const retained = new Set(
      this.uploads.map((upload) => this.#attachmentKey(upload))
    );
    for (const key of this.#audioUploadKeys.keys()) {
      if (!retained.has(key)) {
        this.#audioUploadKeys.delete(key);
      }
    }
  }

  didInsertElement() {
    super.didInsertElement(...arguments);
    this.onSetup?.({
      addFiles: this.addFiles,
      addRecording: this.addRecording,
    });
  }

  @bind
  addFiles(files, opts) {
    if (!this.#canQueueFiles(files.length)) {
      return false;
    }

    this.uppyUpload.addFiles(files, opts);
  }

  willDestroyElement() {
    super.willDestroyElement(...arguments);
    this._listenForPaste(null);
  }

  @action
  addRecording(file, meta) {
    const recording = new LocalRecording(file, meta);
    this.draft.localRecordings ??= trackedArray();
    this.draft.localRecordings.push(recording);
    return this.retryRecording(recording);
  }

  @action
  async retryRecording(recording) {
    if (recording.uploading || !this.#canQueueFiles(1)) {
      return false;
    }
    const draft = this.draft;
    this.#recordingsByFile.set(recording.data, recording);
    recording.uploading = true;
    const [fileId] = await this.uppyUpload
      .addFiles([recording.data], { meta: recording.meta })
      .catch(() => []);
    if (
      fileId &&
      (this.draft !== draft || !draft.localRecordings.includes(recording))
    ) {
      this.uppyUpload.cancelSingleUpload({ fileId });
      return false;
    }
    recording.uploading = !!fileId;
    recording.fileId = fileId;
    return recording.uploading;
  }

  @action
  discardRecording(recording) {
    removeValueFromArray(this.draft.localRecordings, recording);
    this.uppyUpload.clearBufferedUploadError(recording.data);
    if (recording.uploading && recording.fileId) {
      this.uppyUpload.cancelSingleUpload({ fileId: recording.fileId });
    }
  }

  @action
  cancelUploading(upload) {
    this.uppyUpload.cancelSingleUpload({
      fileId: upload.id,
    });
    this.removeUpload(upload);
  }

  @action
  removeUpload(upload) {
    this.#audioUploadKeys.delete(this.#attachmentKey(upload));
    removeValueFromArray(this.uploads, upload);
    this._triggerUploadsChanged();
  }

  @action
  openPreview(upload) {
    const shown = [...this.uploads, ...this.inProgressUploads].filter((item) =>
      this.#previews.has(item)
    );

    // own links to unfinished files, so tiles can release theirs at any time
    const localUrls = [];
    const slides = shown.map((item) => {
      const { type, element, alt } = this.#previews.get(item);
      let src = element.currentSrc || element.src;
      if (item.data instanceof Blob) {
        src = URL.createObjectURL(item.data);
        localUrls.push(src);
      }
      return { type, src, element, alt };
    });

    openLightbox(slides, { index: shown.indexOf(upload) }).finally(() =>
      localUrls.forEach((url) => URL.revokeObjectURL(url))
    );
  }

  @bind
  registerPreview(upload, preview) {
    this.#previews.set(upload, preview);
    return () => {
      if (this.#previews.get(upload) === preview) {
        this.#previews.delete(upload);
      }
    };
  }

  #canQueueFiles(count) {
    const limit = this.siteSettings.simultaneous_uploads;
    const queued =
      this.uppyUpload.uppyWrapper.uppyInstance?.getFiles().length ?? 0;
    return !(limit > 0 && queued + count > limit);
  }

  #attachmentKey(upload) {
    return JSON.stringify([upload.id, upload.file_name]);
  }

  // The input element changes when the composer switches editors.
  _listenForPaste(element) {
    if (this._pasteTarget === element) {
      return;
    }

    // capturing, to take a pasted file before a rich editor reads the paste
    this._pasteTarget?.removeEventListener(
      "paste",
      this._pasteEventListener,
      true
    );
    element?.addEventListener("paste", this._pasteEventListener, true);
    this._pasteTarget = element;
  }

  @bind
  _pasteEventListener(event) {
    // fields rendered inside the input, like an image's alt text, paste too
    if (document.activeElement !== this._pasteTarget) {
      return;
    }

    const { canUpload, canPasteHtml, types } = clipboardHelpers(event, {
      siteSettings: this.siteSettings,
      canUpload: true,
    });

    if (!canUpload || canPasteHtml || types.includes("text/plain")) {
      return;
    }

    if (event && event.clipboardData && event.clipboardData.files) {
      this.uppyUpload.addFiles([...event.clipboardData.files], {
        pasted: true,
      });
      // or a rich editor would insert the clipboard's HTML copy as well
      event.preventDefault();
    }
  }

  _triggerUploadsChanged() {
    this.onUploadChanged?.(this.uploads, {
      inProgressUploadsCount: this.inProgressUploads?.length,
    });
  }

  <template>
    <div class="chat-composer-uploads" ...attributes>
      {{#if this.showUploadsContainer}}
        <div class="chat-composer-uploads-container">
          {{#each this.uploadTiles key="key" as |tile|}}
            <ChatComposerUpload
              @isDone={{tile.done}}
              @isRecording={{tile.recording}}
              @meta={{tile.meta}}
              @onCancel={{fn
                tile.remove
                (if tile.recording tile.recording tile.upload)
              }}
              @onPreview={{fn this.openPreview tile.upload}}
              @onRetry={{if
                tile.failed
                (fn this.retryRecording tile.recording)
              }}
              @registerPreview={{fn this.registerPreview tile.upload}}
              @upload={{tile.upload}}
            />
          {{/each}}
        </div>
      {{/if}}

      <DPickFilesButton
        @allowMultiple={{true}}
        @fileInputClass="hidden-upload-field"
        @fileInputId={{this.fileUploadElementId}}
        @registerFileInput={{this.uppyUpload.setup}}
      />
    </div>
  </template>
}
