import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import DMenu from "discourse/float-kit/components/d-menu";
import { deliverBlobDownload } from "discourse/lib/download-blob";
import getURL from "discourse/lib/get-url";
import { remToPx } from "discourse/lib/rem-to-px";
import Post from "discourse/models/post";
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

const OpenHtml = <template>
  <DButton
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

  @tracked rawEmail = this.args.model.rawEmail || "";
  @tracked textPart = "";
  @tracked htmlPart = "";
  @tracked tab = "raw";
  @tracked compactActions = false;

  constructor() {
    super(...arguments);
    if (this.args.model.id) {
      this.loadRawEmail(this.args.model.id);
    }
  }

  get previewUrl() {
    if (this.tab === "html_part") {
      return getURL(`/posts/${this.args.model.id}/raw-email/preview`);
    }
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
  resizeToolbar([entry]) {
    this.compactActions = entry.contentRect.width < remToPx(36);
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
        {{#if this.rawEmail}}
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
                {{#let
                  (component
                    DButton
                    action=this.downloadEmail
                    icon="download"
                    title="raw_email.download"
                  )
                  as |Download|
                }}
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
                              @label="raw_email.download"
                              {{on "click" menu.close}}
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
                      @label={{unless this.compactActions "raw_email.download"}}
                    />
                    {{#if this.previewUrl}}
                      <OpenHtml
                        class="btn-default btn-small"
                        @href={{this.previewUrl}}
                      />
                    {{/if}}
                  {{/if}}
                {{/let}}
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
                  @value={{this.rawEmail}}
                />
              </tabs.Tab>

              {{#if this.textPart}}
                <tabs.Tab
                  title={{i18n "post.raw_email.displays.text_part.title"}}
                  @key="text_part"
                  @label={{i18n "post.raw_email.displays.text_part.button"}}
                >
                  <EmailSource
                    @label={{i18n "post.raw_email.displays.text_part.title"}}
                    @value={{this.textPart}}
                  />
                </tabs.Tab>
              {{/if}}

              {{#if this.htmlPart}}
                <tabs.Tab
                  title={{i18n "post.raw_email.displays.html_part.title"}}
                  @key="html_part"
                  @label={{i18n "post.raw_email.displays.html_part.button"}}
                >
                  <iframe
                    class="incoming-email-html-part"
                    sandbox=""
                    srcdoc={{this.htmlPart}}
                    title={{i18n "post.raw_email.displays.html_part.title"}}
                  />
                </tabs.Tab>
              {{/if}}
            </:default>
          </DTabs>
        {{else}}
          {{i18n "raw_email.not_available"}}
        {{/if}}
      </:body>
    </DModal>
  </template>
}
