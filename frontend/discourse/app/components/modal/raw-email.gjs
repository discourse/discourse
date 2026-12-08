import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { schedule } from "@ember/runloop";
import { service } from "@ember/service";
import DMenu from "discourse/float-kit/components/d-menu";
import { deliverBlobDownload } from "discourse/lib/download-blob";
import getURL from "discourse/lib/get-url";
import { remToPx } from "discourse/lib/rem-to-px";
import Post from "discourse/models/post";
import DAsyncContent from "discourse/ui-kit/d-async-content";
import DButton from "discourse/ui-kit/d-button";
import DDropdownMenu from "discourse/ui-kit/d-dropdown-menu";
import DModal from "discourse/ui-kit/d-modal";
import DTabs from "discourse/ui-kit/d-tabs";
import dOnResize from "discourse/ui-kit/modifiers/d-on-resize";
import { i18n } from "discourse-i18n";

const EmailSource = <template>
  <textarea
    aria-label={{@label}}
    class="incoming-email-raw"
    readonly
    spellcheck="false"
    value={{@value}}
  />
</template>;

const Download = <template>
  <DButton
    data-email-action="download"
    ...attributes
    @action={{@action}}
    @icon="download"
    @label={{@label}}
    @title="raw_email.download"
  />
</template>;

const OpenHtml = <template>
  <DButton
    data-email-action="open-html"
    rel="noopener noreferrer"
    target="_blank"
    ...attributes
    @href={{@href}}
    @icon="up-right-from-square"
    @label="raw_email.open_html"
  />
</template>;

export default class RawEmailComponent extends Component {
  @service dialog;

  @tracked tab = "raw";
  @tracked compactActions = false;

  #lastFocusedAction = "download";

  get previewUrl() {
    if (this.tab === "html_part") {
      return getURL(`/posts/${this.args.model.id}/raw-email/preview`);
    }
  }

  @action
  async downloadEmail(rawEmail, closeMenu) {
    closeMenu?.();
    const filename = this.args.model.id
      ? `incoming-email-${this.args.model.id}.eml`
      : "incoming-email.eml";

    try {
      await deliverBlobDownload(
        new Blob([rawEmail], { type: "message/rfc822" }),
        {
          fallbackFilename: filename,
        }
      );
    } catch {
      this.dialog.alert(i18n("generic_error"));
    }
  }

  @action
  async loadEmail() {
    const { id, rawEmail } = this.args.model;
    const email = id ? await Post.loadRawEmail(id) : { raw_email: rawEmail };
    return email.raw_email ? email : null;
  }

  @action
  rememberAction({ target }) {
    if (target.dataset.emailAction) {
      this.#lastFocusedAction = target.dataset.emailAction;
    }
  }

  @action
  resizeToolbar([{ target: toolbar, contentRect }]) {
    const compact = contentRect.width < remToPx(36);
    if (compact === this.compactActions) {
      return;
    }

    this.compactActions = compact;
    if (
      this.previewUrl &&
      toolbar.querySelector(".incoming-email-modal__actions:focus-within")
    ) {
      const selector = compact
        ? "[data-trigger]"
        : `[data-email-action="${this.#lastFocusedAction}"]`;
      schedule("afterRender", () => toolbar.querySelector(selector)?.focus());
    }
  }

  <template>
    <DModal
      class="incoming-email-modal"
      @autofocus="close"
      @bodyClass="incoming-email-modal__body"
      @closeModal={{@closeModal}}
      @title={{i18n "raw_email.title"}}
    >
      <:body>
        <DAsyncContent @asyncData={{this.loadEmail}}>
          <:loading><span role="status">{{i18n "loading"}}</span></:loading>
          <:content as |email|>
            <DTabs
              class="incoming-email-modal__tabs"
              @active={{this.tab}}
              @label={{i18n "raw_email.formats"}}
              @onActivate={{fn (mut this.tab)}}
            >
              <:header as |header|>
                <div
                  class="incoming-email-modal__toolbar"
                  {{dOnResize this.resizeToolbar}}
                >
                  <header.Tablist />
                  <div
                    class="incoming-email-modal__actions"
                    {{on "focusin" this.rememberAction}}
                  >
                    {{#if (and this.compactActions this.previewUrl)}}
                      <DMenu
                        @icon="ellipsis"
                        @identifier="incoming-email-actions"
                        @inline={{true}}
                        @placement="bottom-end"
                        @title={{i18n "more_options"}}
                        @triggerClass="btn-default btn-small"
                      >
                        <:content as |menu|>
                          <DDropdownMenu as |dropdown|>
                            <dropdown.item>
                              <Download
                                @action={{fn
                                  this.downloadEmail
                                  email.raw_email
                                  menu.close
                                }}
                                @label="raw_email.download"
                              />
                            </dropdown.item>
                            <dropdown.item>
                              <OpenHtml
                                @href={{this.previewUrl}}
                                {{on "click" menu.close}}
                              />
                            </dropdown.item>
                          </DDropdownMenu>
                        </:content>
                      </DMenu>
                    {{else}}
                      <Download
                        class="btn-default btn-small"
                        @action={{fn this.downloadEmail email.raw_email}}
                        @label={{unless
                          this.compactActions
                          "raw_email.download"
                        }}
                      />
                      {{#if this.previewUrl}}
                        <OpenHtml
                          class="btn-default btn-small"
                          @href={{this.previewUrl}}
                        />
                      {{/if}}
                    {{/if}}
                  </div>
                </div>
              </:header>
              <:default as |tabs|>
                <tabs.Tab
                  title={{i18n "post.raw_email.displays.raw.title"}}
                  @key="raw"
                  @label={{i18n "post.raw_email.displays.raw.button"}}
                >
                  <EmailSource
                    @label={{i18n "post.raw_email.displays.raw.title"}}
                    @value={{email.raw_email}}
                  />
                </tabs.Tab>

                {{#if email.text_part}}
                  <tabs.Tab
                    title={{i18n "post.raw_email.displays.text_part.title"}}
                    @key="text_part"
                    @label={{i18n "post.raw_email.displays.text_part.button"}}
                  >
                    <EmailSource
                      @label={{i18n "post.raw_email.displays.text_part.title"}}
                      @value={{email.text_part}}
                    />
                  </tabs.Tab>
                {{/if}}

                {{#if email.html_part}}
                  <tabs.Tab
                    title={{i18n "post.raw_email.displays.html_part.title"}}
                    @key="html_part"
                    @label={{i18n "post.raw_email.displays.html_part.button"}}
                  >
                    <iframe
                      class="incoming-email-html-part"
                      sandbox=""
                      srcdoc={{email.html_part}}
                      title={{i18n "post.raw_email.displays.html_part.title"}}
                    />
                  </tabs.Tab>
                {{/if}}
              </:default>
            </DTabs>
          </:content>
          <:empty>{{i18n "raw_email.not_available"}}</:empty>
        </DAsyncContent>
      </:body>
    </DModal>
  </template>
}
