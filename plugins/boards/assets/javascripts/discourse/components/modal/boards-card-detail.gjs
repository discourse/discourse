import Component from "@glimmer/component";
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
import { escapeExpression } from "discourse/lib/utilities";
import EmailGroupUserChooser from "discourse/select-kit/components/email-group-user-chooser";
import DAsyncContent from "discourse/ui-kit/d-async-content";
import DButton from "discourse/ui-kit/d-button";
import DDecoratedHtml from "discourse/ui-kit/d-decorated-html";
import DModal from "discourse/ui-kit/d-modal";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import DSelectUser from "discourse/ui-kit/select/recipes/users/d-select-user";
import { i18n } from "discourse-i18n";
import BoardsEditableTitle from "../boards-editable-title.gjs";

export default class BoardsCardDetail extends Component {
  @service siteSettings;
  @service currentUser;
  @service toasts;

  get isReadOnly() {
    return !this.args.model.board.canWrite;
  }

  get card() {
    return this.args.model.card;
  }

  get hasNotes() {
    return Boolean(this.card.notes?.trim());
  }

  get isHeaderOnly() {
    return this.isReadOnly && !this.hasNotes;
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
  async loadNotes() {
    const result = await ajax(
      `/boards/api/boards/${this.card.board_id}/cards/${this.card.id}`
    );
    return result.card;
  }

  /** Notes have no uploader yet, and the editor would save a pasted file as "[image]". */
  @action
  blockFiles(event) {
    const transfer = event.clipboardData ?? event.dataTransfer;
    if (![...(transfer?.items ?? [])].some((item) => item.kind === "file")) {
      return;
    }

    event.preventDefault();
    event.stopPropagation();
    this.toasts.error({
      data: { message: i18n("boards.board.notes_files_unsupported") },
      duration: "short",
    });
  }

  @action
  onAssignedChanged(field, value) {
    field.set(value || []);
  }

  @action
  async save(data) {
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
      tag_ids:
        !this.isNew && !tagIds.length && !tagNames.length ? [""] : tagIds,
      tag_names: tagNames,
      assigned_to_name: data.assigned_to[0] || null,
    };
    try {
      if (this.isNew) {
        await this.args.model.onCreateCard(updates);
      } else {
        await this.args.model.onUpdateCard(this.args.model.card.id, updates);
      }
      this.args.closeModal();
    } catch {
      // modal stays open — popupAjaxError already handles the error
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

  <template>
    <DModal
      class={{dConcatClass
        "discourse-boards-card-detail-modal"
        (if this.isReadOnly "--read-only")
        (if this.isHeaderOnly "--header-only")
      }}
      @bodyClass={{if this.isHeaderOnly "empty"}}
      @closeModal={{@closeModal}}
      @hidden={{@hidden}}
      @hideHeader={{not this.isReadOnly}}
      @inline={{@inline}}
      @submitOnEnter={{false}}
      @title={{this.titleHtml}}
      {{didInsert this.viewCard}}
    >
      <:belowModalTitle>
        {{#if this.tagsHtml}}
          <div class="discourse-boards-card-detail__tags">
            {{this.tagsHtml}}
          </div>
        {{/if}}
      </:belowModalTitle>
      <:body>
        {{#if this.isReadOnly}}
          {{#if this.hasNotes}}
            <DAsyncContent @asyncData={{this.loadNotes}}>
              <:content as |card|>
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
              </:content>
            </DAsyncContent>
          {{/if}}
        {{else}}
          <Form @data={{this.formData}} @onSubmit={{this.save}} as |form data|>
            <BoardsEditableTitle
              @form={{form}}
              @name="title"
              @placeholder={{i18n "boards.board.title_placeholder"}}
              @showClose={{false}}
              @title={{i18n "boards.board.title"}}
            />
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
                  {{on "paste" this.blockFiles capture=true}}
                  {{on "drop" this.blockFiles capture=true}}
                >
                  <field.Control
                    @forceEditorMode={{USER_OPTION_COMPOSITION_MODES.rich}}
                    @height={{300}}
                  />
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
                        @includeGroups="visible"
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
                        @options={{hash
                          maximum=1
                          excludeCurrentUser=false
                          includeGroups=true
                        }}
                        @value={{data.assigned_to}}
                      />
                    {{/if}}
                  </field.Control>
                </form.Field>
              {{/if}}
            </form.Section>

            <form.Actions>
              <form.Submit />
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
