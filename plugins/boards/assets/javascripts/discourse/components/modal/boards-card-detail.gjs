import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import EmberObject, { action } from "@ember/object";
import didInsert from "@ember/render-modifiers/modifiers/did-insert";
import { service } from "@ember/service";
import { trustHTML } from "@ember/template";
import Form from "discourse/components/form";
import { ajax } from "discourse/lib/ajax";
import { USER_OPTION_COMPOSITION_MODES } from "discourse/lib/constants";
import legacyPickOne from "discourse/lib/legacy-pick-one";
import renderTags from "discourse/lib/render-tags";
import { emojiUnescape } from "discourse/lib/text";
import { isImage } from "discourse/lib/uploads";
import UppyUpload from "discourse/lib/uppy/uppy-upload";
import { escapeExpression } from "discourse/lib/utilities";
import EmailGroupUserChooser from "discourse/select-kit/components/email-group-user-chooser";
import { and, or } from "discourse/truth-helpers/index";
import DAsyncContent from "discourse/ui-kit/d-async-content";
import DButton from "discourse/ui-kit/d-button";
import DDecoratedHtml from "discourse/ui-kit/d-decorated-html";
import DModal from "discourse/ui-kit/d-modal";
import DPickFilesButton from "discourse/ui-kit/d-pick-files-button";
import DUploadOverlay from "discourse/ui-kit/d-upload-overlay";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import dUniqueId from "discourse/ui-kit/helpers/d-unique-id";
import DSelectUser from "discourse/ui-kit/select/recipes/users/d-select-user";
import { i18n } from "discourse-i18n";
import BoardsCardAttachments from "../boards-card-attachments.gjs";
import BoardsEditableTitle from "../boards-editable-title.gjs";

export default class BoardsCardDetail extends Component {
  @service siteSettings;
  @service currentUser;
  @service a11y;

  @tracked saving = false;

  modalId = `boards-card-detail-${dUniqueId()}`;
  uppyUpload = new UppyUpload(this, {
    id: this.modalId,
    type: "boards_card",
    isUploadedFileAllowed: () => !this.saving && !this.args.hidden,
    uploadDone: (upload) => this.#addAttachment(upload),
    uploadDropTargetOptions: () => ({
      target: `#${this.modalId}, #${this.modalId} + .d-modal__backdrop`,
    }),
  });

  #savedCard = tracked(null);
  #pendingAttachments = tracked([]);
  #removedAttachmentIds = tracked([]);

  get isReadOnly() {
    return !this.args.model.board.canWrite;
  }

  get card() {
    return this.args.model.card;
  }

  get attachments() {
    const removedIds = this.#removedAttachmentIds.value;
    const byId = new Map(
      (this.#savedCard.value?.attachments ?? []).map((upload) => [
        upload.id,
        upload,
      ])
    );
    for (const upload of this.#pendingAttachments.value) {
      if (!byId.has(upload.id)) {
        byId.set(upload.id, upload);
      }
    }
    return [...byId.values()].filter(
      (upload) => !removedIds.includes(upload.id)
    );
  }

  get hasAttachments() {
    return this.attachments.length > 0;
  }

  get hasSavedNotes() {
    return Boolean(this.#savedCard.value?.notes?.trim());
  }

  get isHeaderOnly() {
    return (
      this.isReadOnly &&
      this.#savedCard.value &&
      !this.hasSavedNotes &&
      !this.hasAttachments
    );
  }

  get isUploading() {
    return this.uppyUpload.uploading || this.uppyUpload.processing;
  }

  get disableSubmit() {
    return this.saving || this.isUploading;
  }

  get titleHtml() {
    const oneboxTitle = this.isReadOnly
      ? this.card.inline_onebox_data?.title
      : null;
    const title = oneboxTitle || this.card.title || "";
    return trustHTML(emojiUnescape(escapeExpression(title)));
  }

  get tagsHtml() {
    const assignee = this.card.assigned_to;
    // Topic-shaped so tag list callbacks append the assignee as they do for topics.
    const topicLike = EmberObject.create({
      tags: this.card.tags || [],
      assigned_to_user: assignee?.type === "User" ? assignee : null,
      assigned_to_group: assignee?.type === "Group" ? assignee : null,
    });
    const html = renderTags(topicLike);
    return html ? trustHTML(html) : null;
  }

  get formData() {
    const card = this.args.model.card;
    const assignedTo = card.assigned_to;
    return {
      title: card.title || "",
      notes: card.notes || "",
      tags: [...(card.tags || [])],
      assigned_to: assignedTo ? [assignedTo.username || assignedTo.name] : [],
    };
  }

  get isNew() {
    return !!this.args.model.isNew;
  }

  @action
  async loadCard() {
    if (this.isNew) {
      return this.card;
    }

    const result = await ajax(
      `/boards/api/boards/${this.card.board_id}/cards/${this.card.id}`
    );
    this.#savedCard.value = result.card;
    return result.card;
  }

  @action
  uploadPastedFiles(event) {
    const files = Array.from(event.clipboardData?.files ?? []);
    if (!files.length) {
      return;
    }

    event.preventDefault();
    event.stopPropagation();
    if (!this.saving) {
      this.uppyUpload.addFiles(files, { pasted: true });
    }
  }

  @action
  removeAttachment(id) {
    this.#pendingAttachments.value = this.#pendingAttachments.value.filter(
      (upload) => upload.id !== id
    );
    if (this.#savedCard.value?.attachments.some((upload) => upload.id === id)) {
      this.#removedAttachmentIds.value = [
        ...this.#removedAttachmentIds.value,
        id,
      ];
    }
  }

  @action
  onAssignedChanged(field, value) {
    field.set(value || []);
  }

  @action
  async save(data) {
    if (this.disableSubmit) {
      return;
    }

    const tagIds = [];
    const tagNames = [];
    for (const tag of data.tags || []) {
      if (Number.isInteger(tag.id) && tag.id > 0) {
        tagIds.push(tag.id);
      } else if (typeof tag.id === "string" && tag.id.length > 0) {
        tagNames.push(tag.id);
      }
    }

    const updates = {
      title: data.title.trim(),
      notes: data.notes,
      attachment_upload_ids: this.#pendingAttachments.value.map(
        (upload) => upload.id
      ),
      removed_attachment_upload_ids: this.#removedAttachmentIds.value,
      tag_ids:
        !this.isNew && !tagIds.length && !tagNames.length ? [""] : tagIds,
      tag_names: tagNames,
      assigned_to_name: data.assigned_to[0] || null,
    };
    this.saving = true;
    try {
      if (this.isNew) {
        await this.args.model.onCreateCard(updates);
      } else {
        await this.args.model.onUpdateCard(this.args.model.card.id, updates);
      }
      this.args.closeModal();
    } catch {
      // modal stays open — popupAjaxError already handles the error
    } finally {
      this.saving = false;
    }
  }

  @action
  viewCard() {
    if (!this.currentUser) {
      return;
    }

    if (this.isNew) {
      return;
    }

    ajax(
      `/boards/api/boards/${this.args.model.card.board_id}/cards/${this.args.model.card.id}/view`,
      { method: "POST" }
    ).catch(() => {
      // No error message should be shown if this fails,
      // it's purely for history logging.
    });
  }

  #addAttachment(upload) {
    const id = upload.id;
    this.#removedAttachmentIds.value = this.#removedAttachmentIds.value.filter(
      (removedId) => removedId !== id
    );
    if (!this.attachments.some((attachment) => attachment.id === id)) {
      const canPreview =
        isImage(upload.original_filename) &&
        !/^(?:svg|hei[cf])$/i.test(upload.extension);
      this.#pendingAttachments.value = [
        ...this.#pendingAttachments.value,
        { ...upload, preview_url: canPreview ? upload.url : undefined },
      ];
    }
    this.a11y.announce(
      i18n("boards.board.attachments.added", {
        filename: upload.original_filename,
      }),
      "polite"
    );
  }

  <template>
    <DModal
      class={{dConcatClass
        "discourse-boards-card-detail-modal"
        (if this.isReadOnly "--read-only")
        (if this.isHeaderOnly "--header-only")
        (if
          (or
            (not this.isReadOnly) (and this.hasAttachments this.hasSavedNotes)
          )
          "--with-attachments"
        )
      }}
      id={{this.modalId}}
      @bodyClass={{if this.isHeaderOnly "empty"}}
      @closeModal={{@closeModal}}
      @hidden={{@hidden}}
      @hideHeader={{not this.isReadOnly}}
      @inline={{@inline}}
      @submitOnEnter={{false}}
      @title={{this.titleHtml}}
      {{didInsert this.viewCard}}
    >
      <:aboveHeader>
        {{#unless (or this.isReadOnly @hidden)}}
          <DUploadOverlay
            aria-hidden="true"
            class="discourse-boards-card-detail__drop-overlay"
            @title={{i18n "boards.board.attachments.drop_title"}}
          />
        {{/unless}}
      </:aboveHeader>
      <:belowModalTitle>
        {{#if this.tagsHtml}}
          <div class="discourse-boards-card-detail__tags">
            {{this.tagsHtml}}
          </div>
        {{/if}}
      </:belowModalTitle>
      <:body>
        {{#if this.isReadOnly}}
          <DAsyncContent @asyncData={{this.loadCard}}>
            <:content as |card|>
              {{#unless this.isHeaderOnly}}
                <div
                  class={{dConcatClass
                    "discourse-boards-card-detail__layout"
                    (if (and this.hasAttachments this.hasSavedNotes) "--split")
                  }}
                >
                  {{#if card.cooked_notes}}
                    <DDecoratedHtml
                      @className="cooked discourse-boards-card-detail__notes"
                      @html={{trustHTML card.cooked_notes}}
                    />
                  {{else if card.notes}}
                    {{! Cards saved before notes were cooked show plain text until the backfill reaches them }}
                    <div
                      class="discourse-boards-card-detail__notes --plain"
                    >{{card.notes}}</div>
                  {{/if}}
                  {{#if this.hasAttachments}}
                    <BoardsCardAttachments @attachments={{this.attachments}} />
                  {{/if}}
                </div>
              {{/unless}}
            </:content>
          </DAsyncContent>
        {{else}}
          <Form @data={{this.formData}} @onSubmit={{this.save}} as |form data|>
            <BoardsEditableTitle
              @form={{form}}
              @name="title"
              @placeholder={{i18n "boards.board.title_placeholder"}}
              @showClose={{false}}
              @title={{i18n "boards.board.title"}}
            />
            <div class="discourse-boards-card-detail__layout --split">
              <form.Section>
                <form.Field
                  @format="max"
                  @name="notes"
                  @title={{i18n "boards.board.notes"}}
                  @type="composer"
                  as |field|
                >
                  <div
                    class="discourse-boards-card-detail__notes-editor"
                    {{on "paste" this.uploadPastedFiles capture=true}}
                  >
                    <field.Control
                      @forceEditorMode={{USER_OPTION_COMPOSITION_MODES.rich}}
                      @height={{300}}
                    />
                    <p class="discourse-boards-card-detail__upload-hint">
                      {{#if this.isUploading}}
                        {{i18n
                          "boards.board.attachments.uploading"
                          progress=this.uppyUpload.uploadProgress
                        }}
                      {{else}}
                        {{i18n "boards.board.attachments.drop"}}
                      {{/if}}
                    </p>
                  </div>
                </form.Field>
                <form.Field
                  @format="max"
                  @name="tags"
                  @title={{i18n "boards.board.tags"}}
                  @type="tag-chooser"
                  as |field|
                >
                  <field.Control
                    @allowCreate={{true}}
                    @prioritizeRecentTags={{true}}
                  />
                </form.Field>

                {{#if this.siteSettings.assign_enabled}}
                  <form.Field
                    @format="max"
                    @name="assigned_to"
                    @title={{i18n "boards.board.assigned_to"}}
                    @type="custom"
                    as |field|
                  >
                    <field.Control>
                      {{! TODO (select-kit-replacement-cleanup) }}
                      {{#if this.siteSettings.enable_new_select_controls}}
                        <DSelectUser
                          @clearMode="button"
                          @describedBy={{field.describedBy}}
                          @disabled={{field.disabled}}
                          @id={{field.id}}
                          @invalid={{if field.error true false}}
                          @onChange={{legacyPickOne
                            (fn this.onAssignedChanged field)
                          }}
                          @texts={{hash ariaLabel=field.title}}
                          @value={{data.assigned_to}}
                        />
                      {{else}}
                        {{! TODO (select-kit-replacement-cleanup) }}
                        <EmailGroupUserChooser
                          @onChange={{fn this.onAssignedChanged field}}
                          @options={{hash maximum=1 excludeCurrentUser=false}}
                          @value={{data.assigned_to}}
                        />
                      {{/if}}
                    </field.Control>
                  </form.Field>
                {{/if}}
              </form.Section>
              <div class="discourse-boards-card-detail__attachments">
                <DPickFilesButton
                  hidden
                  @allowMultiple={{true}}
                  @registerFileInput={{this.uppyUpload.setup}}
                />
                <DAsyncContent @asyncData={{this.loadCard}}>
                  <:content>
                    <BoardsCardAttachments
                      @attachments={{this.attachments}}
                      @disabled={{this.saving}}
                      @onRemove={{this.removeAttachment}}
                    >
                      <:actions>
                        <DButton
                          class="btn-default"
                          @action={{this.uppyUpload.openPicker}}
                          @disabled={{this.disableSubmit}}
                          @icon="upload"
                          @label="boards.board.attachments.browse"
                        />
                      </:actions>
                    </BoardsCardAttachments>
                  </:content>
                </DAsyncContent>
              </div>
            </div>

            <form.Actions>
              <form.Submit @disabled={{this.disableSubmit}} />
              <form.Button
                class="btn-flat d-modal-cancel"
                @action={{@closeModal}}
                @label="cancel"
              />
            </form.Actions>
          </Form>

          <DButton
            class="btn-flat discourse-boards-card-detail-modal__close"
            @action={{@closeModal}}
            @ariaLabel="modal.close"
            @icon="xmark"
            @title="modal.close"
          />
        {{/if}}
      </:body>
    </DModal>
  </template>
}
