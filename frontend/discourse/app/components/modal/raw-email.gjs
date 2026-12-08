import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { deliverBlobDownload } from "discourse/lib/download-blob";
import getURL from "discourse/lib/get-url";
import Post from "discourse/models/post";
import DButton from "discourse/ui-kit/d-button";
import DModal from "discourse/ui-kit/d-modal";
import { i18n } from "discourse-i18n";

export default class RawEmailComponent extends Component {
  @service dialog;

  @tracked rawEmail = this.args.model.rawEmail || "";
  @tracked textPart = "";
  @tracked htmlPart = "";
  @tracked tab = "raw";

  constructor() {
    super(...arguments);
    if (this.args.model.id) {
      this.loadRawEmail(this.args.model.id);
    }
  }

  get previewUrl() {
    return getURL(`/posts/${this.args.model.id}/raw-email/preview`);
  }

  @action
  async downloadEmail() {
    const filename = this.args.model.id
      ? `incoming-email-${this.args.model.id}.eml`
      : "incoming-email.eml";

    try {
      await deliverBlobDownload(
        new Blob([this.rawEmail], { type: "message/rfc822" }),
        {
          fallbackFilename: filename,
        }
      );
    } catch {
      this.dialog.alert(i18n("generic_error"));
    }
  }

  @action
  async loadRawEmail(postId) {
    const result = await Post.loadRawEmail(postId);
    this.rawEmail = result.raw_email;
    this.textPart = result.text_part;
    this.htmlPart = result.html_part;
  }

  @action
  displayRaw() {
    this.tab = "raw";
  }

  @action
  displayTextPart() {
    this.tab = "text_part";
  }

  @action
  displayHtmlPart() {
    this.tab = "html_part";
  }

  <template>
    <DModal
      class="incoming-email-modal"
      @bodyClass="incoming-email-modal__body"
      @closeModal={{@closeModal}}
      @hideFooter={{not this.rawEmail}}
      @title={{i18n "raw_email.title"}}
    >
      <:body>
        <div class="incoming-email-tabs">
          <DButton
            class="btn-flat"
            @action={{this.displayRaw}}
            @ariaPressed={{eq this.tab "raw"}}
            @label="post.raw_email.displays.raw.button"
            @title="post.raw_email.displays.raw.title"
          />

          {{#if this.textPart}}
            <DButton
              class="btn-flat"
              @action={{this.displayTextPart}}
              @ariaPressed={{eq this.tab "text_part"}}
              @label="post.raw_email.displays.text_part.button"
              @title="post.raw_email.displays.text_part.title"
            />
          {{/if}}

          {{#if this.htmlPart}}
            <DButton
              class="btn-flat"
              @action={{this.displayHtmlPart}}
              @ariaPressed={{eq this.tab "html_part"}}
              @label="post.raw_email.displays.html_part.button"
              @title="post.raw_email.displays.html_part.title"
            />
          {{/if}}
        </div>

        {{#if (eq this.tab "html_part")}}
          <iframe
            class="incoming-email-html-part"
            sandbox=""
            srcdoc={{this.htmlPart}}
            title={{i18n "post.raw_email.displays.html_part.title"}}
          />
        {{else if this.rawEmail}}
          <textarea
            aria-label={{if
              (eq this.tab "raw")
              (i18n "post.raw_email.displays.raw.title")
              (i18n "post.raw_email.displays.text_part.title")
            }}
            class="incoming-email-raw"
            readonly
            spellcheck="false"
            value={{if (eq this.tab "raw") this.rawEmail this.textPart}}
          />
        {{else}}
          {{i18n "raw_email.not_available"}}
        {{/if}}
      </:body>
      <:footer>
        <DButton
          class="btn-default"
          @action={{this.downloadEmail}}
          @icon="download"
          @label="raw_email.download"
        />
        {{#if (eq this.tab "html_part")}}
          <DButton
            class="btn-default"
            rel="noopener noreferrer"
            target="_blank"
            @href={{this.previewUrl}}
            @icon="up-right-from-square"
            @label="raw_email.open_html"
          />
        {{/if}}
      </:footer>
    </DModal>
  </template>
}
