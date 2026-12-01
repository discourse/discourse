import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { hash } from "@ember/helper";
import { on } from "@ember/modifier";
import { action } from "@ember/object";
import { next } from "@ember/runloop";
import DTooltip from "discourse/float-kit/components/d-tooltip";
import DButton from "discourse/ui-kit/d-button";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import icon from "discourse/ui-kit/helpers/d-icon";
import dAutoFocus from "discourse/ui-kit/modifiers/d-auto-focus";
import dDragAndDropTarget from "discourse/ui-kit/modifiers/d-drag-and-drop-target";
import { i18n } from "discourse-i18n";
import DocCategoryTopicChooser from "../doc-category-topic-chooser.js";

/** What a dragged batch selection of links publishes. */
export const LINK_DRAG_TYPE = "doc-index-link";

// Selectors for floating/overlay elements that steal focus from the card.
// When one of these is open, focusout should not auto-confirm the edit.
const FLOATING_ELEMENT_SELECTOR =
  ".fk-d-menu__content, .select-kit-body, .d-modal";

export class IndexEditorLink extends Component {
  @tracked swapping = false;
  @tracked swapTopicContent = [];
  @tracked validationError = null;

  #isNew = false;

  @tracked _editTitle;
  @tracked _editHref;
  @tracked _editType;
  @tracked _editTopicId;
  @tracked _topicOriginalTitle = null;

  constructor() {
    super(...arguments);
    // New empty links auto-enter edit mode
    if (this.editing) {
      this.#isNew = true;
      this.#snapshotLink();
    }
  }

  get editing() {
    return !!this.args.link.isEditing;
  }

  set editing(value) {
    this.args.link.isEditing = value;
  }

  get isTopicLink() {
    if (this.editing) {
      return this._editType === "topic";
    }
    return this.args.link.type === "topic";
  }

  get isDuplicate() {
    return this.args.duplicateHrefs?.has(this.args.link.href);
  }

  get displayTitle() {
    return (
      this.args.link.title ||
      i18n(
        "doc_categories.category_settings.sidebar_structure_editor.link_title_placeholder"
      )
    );
  }

  get canConfirm() {
    return !!this._editHref;
  }

  @action
  switchToManualLink() {
    this._editType = "manual";
    this._editHref = "";
    this.swapping = false;
    this.swapTopicContent = [];
  }

  @action
  switchToTopicLink() {
    this._editType = "topic";
    this._editHref = "";
    this.swapping = true;
  }

  @action
  enterEdit() {
    if (this.args.batchMode) {
      return;
    }
    this.#snapshotLink();
    this.editing = true;
  }

  @action
  confirmEdit() {
    const error = this.#validateLink();
    if (error) {
      this.validationError = error;
      return;
    }
    this.validationError = null;
    this.#applyEdit();
    this.#isNew = false;
    this.editing = false;
    this.swapping = false;
    this.swapTopicContent = [];
  }

  @action
  cancelEdit() {
    this.validationError = null;
    if (this.#isNew) {
      this.editing = false;
      const idx = this.args.section.items.indexOf(this.args.link);
      if (idx !== -1) {
        this.args.section.items.splice(idx, 1);
      }
      this.args.onChange?.();
      return;
    }
    this.editing = false;
    this.swapping = false;
    this.swapTopicContent = [];
  }

  @action
  onCardFocusOut(event) {
    const card = event.currentTarget;

    next(() => {
      if (this.isDestroying) {
        return;
      }

      if (
        card.contains(document.activeElement) ||
        document.querySelector(FLOATING_ELEMENT_SELECTOR)
      ) {
        return;
      }

      if (!this.canConfirm) {
        return;
      }

      const error = this.#validateLink();
      if (error) {
        this.validationError = error;
        return;
      }

      this.validationError = null;
      this.#applyEdit();
      this.#isNew = false;
      this.editing = false;
      this.swapping = false;
      this.swapTopicContent = [];
    });
  }

  /**
   * Where a batch selection landed. Only the batch path asks: an ordinary
   * reorder is the list's, and this row never sees it.
   */
  @action
  onBatchRowDrop({ position }) {
    this.args.onBatchItemDrop(
      this.args.link,
      this.args.section,
      position === "before"
    );
  }

  /** Whether a batch selection of links may land on this row. */
  @action
  canDropBatchLinks() {
    return !!this.args.isBatchDraggingItems;
  }

  @action
  updateTitle(event) {
    this._editTitle = event.target.value;
  }

  @action
  updateHref(event) {
    this._editHref = event.target.value;
  }

  @action
  startSwap() {
    this.swapping = true;
  }

  @action
  onSwapTopic(topicId, topic) {
    if (topic) {
      this._topicOriginalTitle = topic.title || topic.fancy_title;
      this._editTitle = this._topicOriginalTitle;
      this._editHref = `/t/${topic.slug}/${topic.id}`;
      this._editTopicId = topic.id;
    }
    this.swapping = false;
    this.swapTopicContent = [];
  }

  @action
  cancelSwap() {
    this.swapping = false;
    this.swapTopicContent = [];
  }

  @action
  onKeydown(event) {
    if (event.key === "Enter" && this.canConfirm) {
      event.preventDefault();
      this.confirmEdit();
    } else if (event.key === "Escape") {
      if (this.swapping) {
        this.cancelSwap();
      } else {
        this.cancelEdit();
      }
      event.stopPropagation();
    }
  }

  #snapshotLink() {
    this._editTitle = this.args.link.title;
    this._editHref = this.args.link.href;
    this._editType = this.args.link.type;
    this._editTopicId = this.args.link.topic_id;
    this._topicOriginalTitle = this.args.link.topicTitle;
  }

  #applyEdit() {
    const isTopicLink = this._editType === "topic";
    const titleMatchesTopic =
      isTopicLink &&
      (!this._editTitle?.trim() ||
        this._editTitle === this._topicOriginalTitle);

    this.args.link.title = titleMatchesTopic
      ? this._topicOriginalTitle
      : this._editTitle;
    this.args.link.href = this._editHref;
    this.args.link.type = this._editType;
    this.args.link.topic_id = this._editTopicId;
    this.args.link.topicTitle = this._topicOriginalTitle;
    this.args.link.autoTitle = titleMatchesTopic;
    this.args.onChange?.();
  }

  #validateLink() {
    if (!this._editHref?.trim()) {
      return i18n(
        "doc_categories.category_settings.sidebar_structure_editor.validation_empty_link_url"
      );
    }
    if (!this._editTitle?.trim() && this._editType !== "topic") {
      return i18n(
        "doc_categories.category_settings.sidebar_structure_editor.validation_empty_link_title"
      );
    }
    return null;
  }

  <template>
    {{! The row element belongs to the list: it carries the drag registration,
        the class and the keyed identity, and this fills it. }}
    {{#if @batchMode}}
      <label class="doc-category-index-editor__batch-checkbox">
        <input
          checked={{@isSelected}}
          type="checkbox"
          {{on "click" @onToggleSelection}}
        />
      </label>
    {{else if @controls.handle}}
      {{! On every viewport, unlike the grip it replaces: it is the menu
          trigger and the keyboard path as well as the drag. }}
      <@controls.handle class="doc-category-index-editor__drag-handle" />
    {{/if}}

    {{#if this.isDuplicate}}
      <DTooltip
        class="doc-category-index-editor__duplicate-icon"
        @content={{i18n
          "doc_categories.category_settings.sidebar_structure_editor.duplicate_warning"
        }}
      >
        <:trigger>
          {{icon "triangle-exclamation"}}
        </:trigger>
      </DTooltip>
    {{/if}}

    {{#if this.editing}}
      {{! eslint-disable ember/template-no-invalid-interactive }}
      {{! Edit mode: expanded card with all fields. The card is not itself a
          control. It catches keydown and focusout on their way up from the
          fields inside it, so Escape and leaving the card are handled in one
          place rather than on every field. }}
      <div
        class={{dConcatClass
          "doc-category-index-editor__link-card --editing"
          (if this.validationError "--error")
        }}
        {{on "focusout" this.onCardFocusOut}}
        {{on "keydown" this.onKeydown}}
      >
        <div class="doc-category-index-editor__link-edit-row">
          <input
            class="doc-category-index-editor__link-title"
            placeholder={{or
              this._topicOriginalTitle
              (i18n
                "doc_categories.category_settings.sidebar_structure_editor.link_title_placeholder"
              )
            }}
            type="text"
            value={{this._editTitle}}
            {{dAutoFocus selectText=true}}
            {{on "input" this.updateTitle}}
          />
        </div>

        {{#if this.validationError}}
          <div class="doc-category-index-editor__validation-error">
            {{icon "triangle-exclamation"}}
            {{this.validationError}}
          </div>
        {{/if}}

        <div class="doc-category-index-editor__link-edit-row">
          {{#if this.isTopicLink}}
            {{#if this.swapping}}
              <div class="doc-category-index-editor__swap-chooser">
                <DocCategoryTopicChooser
                  @content={{this.swapTopicContent}}
                  @onChange={{this.onSwapTopic}}
                  @options={{hash
                    additionalFilters=@searchFilters
                    docCategoryId=@categoryId
                    none="doc_categories.category_settings.sidebar_structure_editor.select_topic"
                  }}
                  @value={{null}}
                />
                <DButton
                  class="btn-flat btn-small"
                  @action={{this.cancelSwap}}
                  @icon="xmark"
                />
              </div>
            {{else}}
              <span
                class="doc-category-index-editor__link-topic-href --readonly"
              >
                {{this._editHref}}
              </span>
              <DButton
                class="btn-flat btn-small"
                @action={{this.startSwap}}
                @icon="arrows-rotate"
                @label="doc_categories.category_settings.sidebar_structure_editor.replace_topic"
              />
            {{/if}}
          {{else}}
            <input
              class="doc-category-index-editor__link-url"
              placeholder={{i18n
                "doc_categories.category_settings.sidebar_structure_editor.link_url_placeholder"
              }}
              type="text"
              value={{this._editHref}}
              {{on "input" this.updateHref}}
            />
          {{/if}}
        </div>

        <div class="doc-category-index-editor__link-edit-actions">
          {{#if this.isTopicLink}}
            <DButton
              class="btn-flat btn-small"
              @action={{this.switchToManualLink}}
              @icon="link"
              @label="doc_categories.category_settings.sidebar_structure_editor.switch_to_url"
            />
          {{else}}
            <DButton
              class="btn-flat btn-small"
              @action={{this.switchToTopicLink}}
              @icon="file"
              @label="doc_categories.category_settings.sidebar_structure_editor.switch_to_topic"
            />
          {{/if}}
          <DButton
            class="btn-flat btn-small doc-category-index-editor__confirm-edit-btn"
            @action={{this.confirmEdit}}
            @disabled={{not this.canConfirm}}
            @icon="check"
            @title="doc_categories.category_settings.sidebar_structure_editor.confirm_edit"
          />
          <DButton
            class="btn-flat btn-small doc-category-index-editor__cancel-edit-btn"
            @action={{this.cancelEdit}}
            @icon="xmark"
            @title="cancel"
          />
        </div>
      </div>
      {{! eslint-enable ember/template-no-invalid-interactive }}
    {{else}}
      {{! View mode: card/pill with text labels }}
      {{! eslint-disable ember/template-no-invalid-interactive }}
      {{! Batch mode switches the list off, so its row registers no drop target
          and this carries one instead. Gated rather than conditional, since a
          re-curried modifier would re-register mid-drag. }}
      <div
        class={{dConcatClass
          "doc-category-index-editor__link-card"
          (if @isSelected "--selected")
        }}
        {{dDragAndDropTarget
          accepts=LINK_DRAG_TYPE
          acceptsSelf=false
          canDrop=this.canDropBatchLinks
          onDrop=this.onBatchRowDrop
        }}
        {{on "dblclick" this.enterEdit}}
      >
        <div class="doc-category-index-editor__link-card-header">
          <span
            class={{dConcatClass
              "doc-category-index-editor__link-label"
              (unless @link.title "--placeholder")
            }}
          >
            {{this.displayTitle}}
          </span>
          {{#if @link.autoTitle}}
            <DTooltip
              class="doc-category-index-editor__item-badge"
              @content={{i18n
                "doc_categories.category_settings.sidebar_structure_editor.auto_title_tooltip"
              }}
            >
              <:trigger>
                {{icon "discourse-text"}}
              </:trigger>
            </DTooltip>
          {{/if}}
          {{#unless @batchMode}}
            <DButton
              class="btn-flat btn-small doc-category-index-editor__edit-btn"
              @action={{this.enterEdit}}
              @icon="pencil"
              @title="doc_categories.category_settings.sidebar_structure_editor.edit_link"
            />
            {{#if @controls.remove}}
              <@controls.remove
                class="btn-flat btn-small doc-category-index-editor__remove-btn"
              />
            {{/if}}
          {{/unless}}
        </div>
      </div>
    {{/if}}
  </template>
}
