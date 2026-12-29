import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { trustHTML } from "@ember/template";
import DButton from "discourse/ui-kit/d-button";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import { i18n } from "discourse-i18n";
import SuggestedEditRenderedPreview from "./suggested-edit-rendered-preview.gjs";

export default class SuggestedEditChangeItem extends Component {
  static CONTEXT_STEP = 220;

  @tracked visibleBeforeLength = 0;
  @tracked visibleAfterLength = 0;
  @tracked editText = "";

  constructor() {
    super(...arguments);
    this.visibleBeforeLength =
      this.args.change.preview_context_before?.length || 0;
    this.visibleAfterLength =
      this.args.change.preview_context_after?.length || 0;
  }

  get changeNumber() {
    return (this.args.change.position ?? this.args.index ?? 0) + 1;
  }

  get isSideBySide() {
    return (this.args.sourceViewMode ?? this.args.viewMode) === "side-by-side";
  }

  get showRenderedPreview() {
    return (
      this.args.viewMode !== "source" &&
      !this.args.isEditing &&
      !this.isEdited &&
      this.args.renderedPreview?.available &&
      this.args.renderedPreview.inline &&
      this.args.renderedPreview.sideBySide
    );
  }

  get sourceNotice() {
    if (
      this.args.viewMode === "source" ||
      this.args.isEditing ||
      this.isEdited ||
      !this.args.renderedPreview ||
      this.showRenderedPreview
    ) {
      return null;
    }

    return i18n(
      this.args.renderedPreview.unavailableReason === "no_visible_change"
        ? "discourse_suggested_edits.review.preview.no_visible_change"
        : "discourse_suggested_edits.review.preview.source_fallback"
    );
  }

  get isAccepted() {
    return this.args.status === "accepted";
  }

  get isRejected() {
    return this.args.status === "rejected";
  }

  get isEdited() {
    return this.args.editedAfterText !== undefined;
  }

  get editDisabled() {
    return this.args.disabled || this.args.isAnyEditing;
  }

  get visibleContextBefore() {
    if (this.args.suppressContext || !this.visibleBeforeLength) {
      return "";
    }

    return this.args.change.context_before.slice(-this.visibleBeforeLength);
  }

  get visibleContextAfter() {
    if (this.args.suppressContext || !this.visibleAfterLength) {
      return "";
    }

    return this.args.change.context_after.slice(0, this.visibleAfterLength);
  }

  get showVisibleContextBefore() {
    return this.visibleContextBefore.length > 0;
  }

  get showVisibleContextAfter() {
    return this.visibleContextAfter.length > 0;
  }

  get hasMoreContextBefore() {
    return (
      !this.args.suppressContext &&
      this.args.change.context_before.length > this.visibleBeforeLength
    );
  }

  get hasMoreContextAfter() {
    return (
      !this.args.suppressContext &&
      this.args.change.context_after.length > this.visibleAfterLength
    );
  }

  @action
  expandBefore() {
    this.visibleBeforeLength = Math.min(
      this.args.change.context_before.length,
      this.visibleBeforeLength + this.constructor.CONTEXT_STEP
    );
  }

  @action
  expandAfter() {
    this.visibleAfterLength = Math.min(
      this.args.change.context_after.length,
      this.visibleAfterLength + this.constructor.CONTEXT_STEP
    );
  }

  @action
  startEdit() {
    this.editText =
      this.args.editedAfterText ?? this.args.change.after_text ?? "";
    this.args.onEdit?.();
  }

  @action
  handleEditInput(event) {
    this.editText = event.target.value;
  }

  @action
  saveEdit() {
    this.args.onSaveEdit?.(this.editText);
  }

  @action
  cancelEdit() {
    this.args.onCancelEdit?.();
  }

  <template>
    <div
      aria-label={{i18n
        "discourse_suggested_edits.review.change_label"
        number=this.changeNumber
      }}
      class={{dConcatClass
        "suggested-edit-change-item"
        (if this.isAccepted "--accepted")
        (if this.isRejected "--rejected")
        (if @isEditing "--editing")
      }}
      data-change-id={{@change.id}}
      role="group"
      ...attributes
    >
      <div class="suggested-edit-change-item__body">
        {{#if this.showRenderedPreview}}
          <SuggestedEditRenderedPreview
            @preview={{@renderedPreview}}
            @viewMode={{@viewMode}}
          />
        {{else}}
          {{#if this.sourceNotice}}
            <p
              class="suggested-edit-change-item__source-notice"
            >{{this.sourceNotice}}</p>
          {{/if}}
          {{#if this.hasMoreContextBefore}}
            <div class="suggested-edit-change-item__expand --before">
              <DButton
                class="btn-flat btn-small suggested-edit-change-item__expand-control"
                @action={{this.expandBefore}}
                @disabled={{@disabled}}
                @icon="chevron-up"
                @label="discourse_suggested_edits.review.expand_above"
              />
            </div>
          {{/if}}

          {{#if @isEditing}}
            <div class="suggested-edit-change-item__editor">
              <textarea
                aria-label={{i18n
                  "discourse_suggested_edits.review.edit_label"
                  number=this.changeNumber
                }}
                class="suggested-edit-change-item__editor-textarea"
                {{on "input" this.handleEditInput}}
              >{{this.editText}}</textarea>
              <div class="suggested-edit-change-item__editor-actions">
                <DButton
                  class="btn-primary btn-small suggested-edit-change-item__save-edit"
                  @action={{this.saveEdit}}
                  @icon="check"
                  @label="discourse_suggested_edits.review.save_edit"
                />
                <DButton
                  class="btn-default btn-small suggested-edit-change-item__cancel-edit"
                  @action={{this.cancelEdit}}
                  @label="discourse_suggested_edits.review.cancel_edit"
                />
              </div>
            </div>
          {{else if this.isEdited}}
            <div class="suggested-edit-change-item__diff">
              <span class="suggested-edit-change-item__edited-badge">
                {{i18n "discourse_suggested_edits.review.edited"}}
              </span>
              <pre
                class="suggested-edit-change-item__edited-text"
              >{{@editedAfterText}}</pre>
            </div>
          {{else if this.isSideBySide}}
            <div class="suggested-edit-change-item__diff --side-by-side">
              <div class="suggested-edit-change-item__side">
                {{#if this.showVisibleContextBefore}}
                  <pre
                    class="suggested-edit-change-item__context --before"
                  >…{{this.visibleContextBefore}}</pre>
                {{/if}}
                {{trustHTML @change.side_by_side_before_html}}
                {{#if this.showVisibleContextAfter}}
                  <pre
                    class="suggested-edit-change-item__context --after"
                  >{{this.visibleContextAfter}}…</pre>
                {{/if}}
              </div>
              <div class="suggested-edit-change-item__side">
                {{#if this.showVisibleContextBefore}}
                  <pre
                    class="suggested-edit-change-item__context --before"
                  >…{{this.visibleContextBefore}}</pre>
                {{/if}}
                {{trustHTML @change.side_by_side_after_html}}
                {{#if this.showVisibleContextAfter}}
                  <pre
                    class="suggested-edit-change-item__context --after"
                  >{{this.visibleContextAfter}}…</pre>
                {{/if}}
              </div>
            </div>
          {{else}}
            <div class="suggested-edit-change-item__diff">
              {{#if this.showVisibleContextBefore}}
                <pre
                  class="suggested-edit-change-item__context --before"
                >…{{this.visibleContextBefore}}</pre>
              {{/if}}
              {{trustHTML @change.diff_html}}
              {{#if this.showVisibleContextAfter}}
                <pre
                  class="suggested-edit-change-item__context --after"
                >{{this.visibleContextAfter}}…</pre>
              {{/if}}
            </div>
          {{/if}}

          {{#if this.hasMoreContextAfter}}
            <div class="suggested-edit-change-item__expand --after">
              <DButton
                class="btn-flat btn-small suggested-edit-change-item__expand-control"
                @action={{this.expandAfter}}
                @disabled={{@disabled}}
                @icon="chevron-down"
                @label="discourse_suggested_edits.review.expand_below"
              />
            </div>
          {{/if}}
        {{/if}}
      </div>
      <div class="suggested-edit-change-item__actions">
        <div class="suggested-edit-change-item__actions-right">
          <div class="suggested-edit-change-item__decision-actions">
            <DButton
              class="btn-default btn-small suggested-edit-change-item__accept"
              @action={{@onAccept}}
              @ariaPressed={{this.isAccepted}}
              @disabled={{@disabled}}
              @icon="check"
              @label="discourse_suggested_edits.review.accept"
            />
            {{#if @canReword}}
              <DButton
                class="btn-default btn-small suggested-edit-change-item__edit"
                @action={{this.startEdit}}
                @disabled={{this.editDisabled}}
                @icon="pencil"
                @label="discourse_suggested_edits.review.edit"
              />
            {{/if}}
            <DButton
              class="btn-default btn-small suggested-edit-change-item__reject"
              @action={{@onReject}}
              @ariaPressed={{this.isRejected}}
              @disabled={{@disabled}}
              @icon="xmark"
              @label="discourse_suggested_edits.review.reject"
            />
          </div>
        </div>
      </div>
    </div>
  </template>
}
