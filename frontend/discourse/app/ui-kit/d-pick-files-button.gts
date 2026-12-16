import Component from "@glimmer/component";
import { action } from "@ember/object";
import didInsert from "@ember/render-modifiers/modifiers/did-insert";
import { service } from "@ember/service";
import { isBlank } from "@ember/utils";
import { modifier } from "ember-modifier";
import type DialogService from "discourse/dialog-holder/services/dialog";
import noop from "discourse/helpers/noop";
import { bind } from "discourse/lib/decorators";
import {
  authorizedExtensions,
  authorizesAllExtensions,
} from "discourse/lib/uploads";
import type User from "discourse/models/user";
import type { CapabilitiesService } from "discourse/services/capabilities";
import type SiteSettingsService from "discourse/services/site-settings";
import DButton from "discourse/ui-kit/d-button";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import { i18n } from "discourse-i18n";

interface DPickFilesButtonSignature {
  Args: {
    /** The id of the file input. */
    fileInputId?: string | null;

    /** The class of the file input. */
    fileInputClass?: string | null;

    /** Whether the file input is disabled. */
    fileInputDisabled?: boolean;

    /** The accepted file extensions or MIME types, overriding the site's authorized extensions. */
    acceptedFormatsOverride?: string | string[] | null;

    /** The accepted types named in the message shown for a file of another type. */
    acceptedFileTypesString?: string;

    /** Whether several files can be picked. */
    allowMultiple?: boolean;

    /** Whether to show a button that opens the file picker. */
    showButton?: boolean;

    /** The icon of the button. */
    icon?: string;

    /** The translation key of the button's label. */
    label?: string;

    /** Extra classes for the button. */
    class?: string;

    /** Called with the picked files once their types are checked. */
    onFilesPicked?: (files: FileList) => void;

    /** Called with the file input once it is rendered. */
    registerFileInput?: (element: HTMLInputElement) => void;

    /** The user whose role decides the accepted formats, such as before a signup. Defaults to the current user. */
    currentUser?: { staff: boolean };
  };

  Element: HTMLDivElement;
}

/**
 * This picker is intended to be used with UppyUploadMixin or with
 * ComposerUploadUppy, which is why there are no change events registered
 * for the input. They are handled by the uppy mixins directly.
 *
 * However, if you provide an onFilesPicked action to this component, the change
 * binding will still be added, and the file type will be validated here. This
 * is sometimes useful if you need to do something outside the uppy upload with
 * the file, such as directly using JSON or CSV data from a file in JS.
 */
export default class DPickFilesButton extends Component<DPickFilesButtonSignature> {
  @service declare capabilities: CapabilitiesService;
  @service declare currentUser: User;
  @service declare dialog: DialogService;
  @service declare siteSettings: SiteSettingsService;

  fileInput?: HTMLInputElement;

  trackFileInput = modifier((element: HTMLInputElement) => {
    this.fileInput = element;
    if (this.args.onFilesPicked) {
      element.addEventListener("change", this.onChange, false);
      return () => element.removeEventListener("change", this.onChange);
    }
  });

  get #user() {
    return this.args.currentUser ?? this.currentUser;
  }

  get acceptsAllFormats() {
    return (
      this.capabilities.isIOS ||
      (!this.args.acceptedFormatsOverride &&
        authorizesAllExtensions(this.#user.staff, this.siteSettings))
    );
  }

  get acceptedFormats() {
    // the acceptedFormatsOverride can be a list of extensions or mime types
    if (!isBlank(this.args.acceptedFormatsOverride)) {
      return this.args.acceptedFormatsOverride;
    }

    const extensions = authorizedExtensions(
      this.#user.staff,
      this.siteSettings
    );

    return extensions.map((ext: string) => `.${ext}`).join();
  }

  @bind
  onChange() {
    const files = this.fileInput!.files;
    this._filesPicked(files);
  }

  @action
  openSystemFilePicker() {
    this.fileInput!.click();
  }

  _filesPicked(files: FileList | null) {
    if (!files || !files.length) {
      return;
    }

    if (!this._haveAcceptedTypes(files)) {
      const message = i18n("pick_files_button.unsupported_file_picked", {
        types: this.args.acceptedFileTypesString,
      });
      this.dialog.alert(message);
      return;
    }

    if (typeof this.args.onFilesPicked === "function") {
      this.args.onFilesPicked(files);
    }
  }

  _haveAcceptedTypes(files: FileList) {
    for (const file of files) {
      if (!this._hasAcceptedExtensionOrType(file)) {
        return false;
      }
    }
    return true;
  }

  _hasAcceptedExtensionOrType(file: File) {
    const extension = this._fileExtension(file.name);
    return (
      this.acceptedFormats.includes(`.${extension}`) ||
      this.acceptedFormats.includes(file.type)
    );
  }

  _fileExtension(fileName: string) {
    return fileName.split(".").pop();
  }

  <template>
    <div class="pick-files-button" ...attributes>
      {{#if @showButton}}
        <DButton
          class={{dConcatClass @class "btn-default"}}
          @action={{this.openSystemFilePicker}}
          @icon={{@icon}}
          @label={{@label}}
        />
      {{/if}}
      {{#if this.acceptsAllFormats}}
        <input
          class={{@fileInputClass}}
          disabled={{@fileInputDisabled}}
          id={{@fileInputId}}
          multiple={{@allowMultiple}}
          type="file"
          {{this.trackFileInput}}
          {{didInsert (or @registerFileInput (noop))}}
        />
      {{else}}
        <input
          accept={{this.acceptedFormats}}
          class={{@fileInputClass}}
          disabled={{@fileInputDisabled}}
          id={{@fileInputId}}
          multiple={{@allowMultiple}}
          type="file"
          {{this.trackFileInput}}
          {{didInsert (or @registerFileInput (noop))}}
        />
      {{/if}}
    </div>
  </template>
}
