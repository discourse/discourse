import Component from "@glimmer/component";
import { action } from "@ember/object";
import { next, schedule } from "@ember/runloop";
import { service } from "@ember/service";
import { dasherize } from "@ember/string";
import { trustHTML } from "@ember/template";
import { modifier } from "ember-modifier";
import { bind } from "discourse/lib/decorators";
import { resettableTracked } from "discourse/lib/tracked-tools";
import {
  authorizedExtensions,
  authorizesAllExtensions,
  authorizesOneOrMoreExtensions,
  isAudio,
  isAuthorizedFile,
  isImage,
  isVideo,
} from "discourse/lib/uploads";
import UppyUpload from "discourse/lib/uppy/uppy-upload";
import DButton from "discourse/ui-kit/d-button";
import DCookText from "discourse/ui-kit/d-cook-text";
import DPickFilesButton from "discourse/ui-kit/d-pick-files-button";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";

function mediaFilename(markdown) {
  return /^!\[(.*)\|(?:\d+x\d+|audio|video)\]\(/u.exec(markdown)?.[1];
}

function savedFilename(markdown) {
  return /^!?\[([^\]|]+)(?:\|[^\]]*)?\]\(/u.exec(markdown)?.[1] || markdown;
}

function matchesFieldType(file, types) {
  const name = file.name.toLowerCase();
  const mime = file.type.toLowerCase();

  return types.some((type) => {
    if (type.startsWith(".")) {
      return name.endsWith(type);
    }
    if (type.endsWith("/*")) {
      return mime.startsWith(type.slice(0, -1));
    }
    return mime === type;
  });
}

export default class FormTemplateFieldUpload extends Component {
  @service appEvents;
  @service composer;
  @service currentUser;
  @service dialog;
  @service siteSettings;

  @resettableTracked uploadValue = this.args.value || "";
  fileUploadElementId = `${dasherize(this.args.id.toString())}-uploader`;

  uppyUpload = new UppyUpload(this, {
    id: this.args.id,
    type: "composer",
    uploadDone: this.uploadDone,
    isUploadedFileAllowed: this.isUploadedFileAllowed,
  });

  registerWithComposer = modifier(() => {
    if (this.args.uppyComposerUpload) {
      return this.composer.registerFormTemplateUpload(this.uppyUpload);
    }
  });

  constructor() {
    super(...arguments);
    this.appEvents.on("composer:replace-text", this, this.handleReplaceText);
  }

  willDestroy() {
    super.willDestroy(...arguments);
    this.appEvents.off("composer:replace-text", this, this.handleReplaceText);
  }

  get uploadStatusLabel() {
    return this.uppyUpload.uploading || this.uppyUpload.processing
      ? "form_templates.upload_field.uploading"
      : "form_templates.upload_field.upload";
  }

  get disabled() {
    return this.uppyUpload.uploading || this.uppyUpload.processing;
  }

  get fieldTypes() {
    if (
      !authorizesOneOrMoreExtensions(this.currentUser?.staff, this.siteSettings)
    ) {
      return [];
    }

    const configured = this.args.attributes?.file_types;
    if (!configured) {
      return null;
    }

    const types = String(configured)
      .toLowerCase()
      .split(",")
      .map((type) => type.trim())
      .filter(Boolean);
    if (!types.length) {
      return null;
    }

    return types.filter(
      (type) => !type.startsWith(".") || this.siteAllowsFile(type)
    );
  }

  get hasNoFieldTypes() {
    return this.fieldTypes?.length === 0;
  }

  get uploads() {
    return this.uploadValue ? this.uploadValue.split("\n").filter(Boolean) : [];
  }

  @action
  removeUpload(index) {
    const uploads = this.uploads;
    uploads.splice(index, 1);
    this.uploadValue = uploads.join("\n");
    schedule("afterRender", () => this.args.onChange?.());
  }

  @action
  handleReplaceText(oldVal, newVal) {
    if (!this.uploadValue?.includes(oldVal)) {
      return;
    }

    this.uploadValue = this.uploadValue.replace(oldVal, newVal ?? "");

    schedule("afterRender", () => {
      this.args.onChange?.();
    });
  }

  siteAllowsFile(name) {
    const staff = this.currentUser.staff;
    return (
      authorizesAllExtensions(staff, this.siteSettings) ||
      isAuthorizedFile(name, staff, this.siteSettings)
    );
  }

  @bind
  isUploadedFileAllowed(file) {
    const types = this.fieldTypes;
    if (!types) {
      return true;
    }

    if (this.siteAllowsFile(file.name) && matchesFieldType(file, types)) {
      return true;
    }

    const fieldTypes = types.join(", ");
    const restrictedMimeTypes =
      types.some((type) => type.includes("/")) &&
      !authorizesAllExtensions(this.currentUser.staff, this.siteSettings);
    this.dialog.alert(
      restrictedMimeTypes
        ? i18n("form_templates.upload_field.type_and_extension_required", {
            types: fieldTypes,
            extensions: authorizedExtensions(
              this.currentUser.staff,
              this.siteSettings
            )
              .map((ext) => `.${ext}`)
              .join(", "),
          })
        : i18n("pick_files_button.unsupported_file_picked", {
            types: fieldTypes,
          })
    );
    return false;
  }

  @bind
  uploadDone(upload) {
    // If re-uploading, clear the existing file if multiple aren't allowed
    if (!this.args.attributes?.allow_multiple && this.uploadValue) {
      this.uploadValue = "";
    }

    const uploadMarkdown = this.buildMarkdown(upload);
    if (this.uploadValue && this.uppyUpload.allowMultipleFiles) {
      // multiple file upload
      this.uploadValue = `${this.uploadValue}\n${uploadMarkdown}`;
    } else {
      // single file upload
      this.uploadValue = uploadMarkdown;
    }

    next(this, () => {
      this.args.onChange(this.uploadValue);
      document
        .querySelector(`textarea[name="${this.args.id}"]`)
        ?.dispatchEvent(new Event("input", { bubbles: true }));
    });
  }

  buildMarkdown(upload) {
    if (isImage(upload.url)) {
      return `![${upload.file_name}|${upload.width}x${upload.height}](${upload.short_url})`;
    }

    if (isAudio(upload.url)) {
      return `![${upload.file_name}|audio](${upload.short_url})`;
    }

    if (isVideo(upload.url)) {
      return `![${upload.file_name}|video](${upload.short_url})`;
    }

    return `[${upload.file_name}|attachment](${upload.short_url}) (${upload.human_filesize})`;
  }

  <template>
    <div
      class="control-group form-template-field"
      data-field-type="upload"
      {{this.registerWithComposer}}
    >
      {{#if @attributes.label}}
        <label class="form-template-field__label">
          {{@attributes.label}}
          {{#if @validations.required}}
            {{dIcon "asterisk" class="form-template-field__required-indicator"}}
          {{/if}}
        </label>
      {{/if}}

      {{#if @attributes.description}}
        <span class="form-template-field__description">
          {{trustHTML @attributes.description}}
        </span>
      {{/if}}

      {{#if this.hasNoFieldTypes}}
        <p class="form-template-field__upload-unavailable">
          {{i18n "post.errors.no_uploads_authorized"}}
        </p>
      {{else}}
        <DPickFilesButton
          @acceptedFormatsOverride={{this.fieldTypes}}
          @allowMultiple={{@attributes.allow_multiple}}
          @fileInputClass="form-template-field__upload"
          @fileInputDisabled={{this.disabled}}
          @fileInputId={{this.fileUploadElementId}}
          @icon="upload"
          @label={{this.uploadStatusLabel}}
          @registerFileInput={{this.uppyUpload.setup}}
          @showButton={{true}}
        />
      {{/if}}

      {{#if this.uploads}}
        <ul class="form-template-field__uploaded-files">
          {{#each this.uploads as |upload index|}}
            <li>
              {{#if @value}}
                <span>{{savedFilename upload}}</span>
              {{else}}
                <DCookText
                  class="form-template-field__upload-preview"
                  @rawText={{upload}}
                />
                {{#let (mediaFilename upload) as |filename|}}
                  {{#if filename}}<span>{{filename}}</span>{{/if}}
                {{/let}}
              {{/if}}
              <DButton
                class="form-template-field__remove-upload"
                @action={{fn this.removeUpload index}}
                @disabled={{this.disabled}}
                @icon="xmark"
                @label="form_templates.upload_field.remove"
              />
            </li>
          {{/each}}
        </ul>
      {{/if}}

      <textarea
        aria-hidden="true"
        class="form-template-field__upload-hidden-input"
        name={{@id}}
        required={{if @validations.required "required" ""}}
        tabindex="-1"
        value={{this.uploadValue}}
      ></textarea>
    </div>
  </template>
}
