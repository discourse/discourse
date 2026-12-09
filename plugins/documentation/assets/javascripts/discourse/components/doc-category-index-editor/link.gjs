import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { uniqueId } from "@ember/helper";
import { action } from "@ember/object";
import didInsert from "@ember/render-modifiers/modifiers/did-insert";
import DTooltip from "discourse/float-kit/components/d-tooltip";
import DButton from "discourse/ui-kit/d-button";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import dElement from "discourse/ui-kit/helpers/d-element";
import icon from "discourse/ui-kit/helpers/d-icon";
import dAutoFocus from "discourse/ui-kit/modifiers/d-auto-focus";
import dCloseOnClickOutside from "discourse/ui-kit/modifiers/d-close-on-click-outside";
import dDragAndDropTarget from "discourse/ui-kit/modifiers/d-drag-and-drop-target";
import { i18n } from "discourse-i18n";
import { topicLinkAttributes } from "../../lib/doc-index-tree.js";
import DocCategoryTopicChooser from "../doc-category-topic-chooser.js";

export const LINK_DRAG_TYPE = "doc-index-link";

const LinkStatus = <template>
  {{#if @duplicate}}
    {{#let
      (i18n
        "documentation.category_settings.sidebar_structure_editor.duplicate_warning"
      )
      as |warning|
    }}
      <DTooltip
        aria-label={{warning}}
        class="doc-category-index-editor__duplicate-icon"
        tabindex="0"
        @content={{warning}}
      >
        <:trigger>{{icon "triangle-exclamation"}}</:trigger>
      </DTooltip>
    {{/let}}
  {{/if}}
  {{#if @hasCustomTitle}}
    {{#let (dElement (if @editButtonId "label" "span")) as |Badge|}}
      <Badge
        class="doc-category-index-editor__item-badge"
        for={{@editButtonId}}
        title={{@topicTitle}}
      >
        {{i18n
          "documentation.category_settings.sidebar_structure_editor.custom_title"
        }}
      </Badge>
    {{/let}}
  {{/if}}
</template>;

const LinkCardLabel = <template>
  <span
    class={{dConcatClass
      "doc-category-index-editor__link-label"
      (unless @link.title "--placeholder")
    }}
  >
    {{@title}}
  </span>
</template>;

export class IndexEditorLink extends Component {
  @tracked choosingTopic = false;
  @tracked validationError = null;

  #returnFocusToTitle = false;

  get editing() {
    return !!this.args.link.isEditing;
  }

  set editing(value) {
    this.args.link.isEditing = value;
  }

  get isTopicLink() {
    return this.args.link.type === "topic";
  }

  get hasCustomTitle() {
    return this.isTopicLink && this.args.link.autoTitle === false;
  }

  get showsTopicChooser() {
    return this.isTopicLink || this.choosingTopic;
  }

  get isDuplicate() {
    return this.args.duplicateHrefs?.has(this.args.link.href);
  }

  get displayTitle() {
    return (
      this.args.link.title ||
      i18n(
        "documentation.category_settings.sidebar_structure_editor.link_title_placeholder"
      )
    );
  }

  get editLabel() {
    return i18n(
      "documentation.category_settings.sidebar_structure_editor.edit_link_title",
      {
        title: this.displayTitle,
      }
    );
  }

  @action
  switchToManualLink() {
    this.choosingTopic = false;
    if (!this.isTopicLink) {
      return;
    }
    Object.assign(this.args.link, {
      type: "manual",
      href: "",
      topic_id: null,
      topicTitle: null,
      autoTitle: false,
    });
    this.args.onChange?.();
  }

  @action
  enterEdit() {
    this.editing = true;
  }

  @action
  focusTitleAfterEdit(button) {
    if (this.#returnFocusToTitle) {
      this.#returnFocusToTitle = false;
      button.focus({ preventScroll: true });
    }
  }

  @action
  resetTitle(titleInputId) {
    const link = this.args.link;
    link.title = link.topicTitle;
    link.autoTitle = true;
    this.args.onChange?.();
    document.getElementById(titleInputId)?.focus();
  }

  @action
  onOutsideClick() {
    this.#closeEditor();
  }

  @action
  onBatchRowDrop({ position }) {
    this.args.onBatchItemDrop(
      this.args.link,
      this.args.section,
      position === "before"
    );
  }

  @action
  canDropBatchLinks() {
    return !!this.args.isBatchDraggingItems;
  }

  @action
  updateTitle(event) {
    const link = this.args.link;
    link.title = event.target.value;
    if (this.isTopicLink) {
      const title = link.title.trim();
      link.autoTitle = !title || title === link.topicTitle;
    }
    this.validationError = null;
    this.args.onChange?.();
  }

  @action
  finishTitle() {
    const link = this.args.link;
    const title =
      (this.isTopicLink && link.autoTitle
        ? link.topicTitle
        : link.title
      )?.trim() || "";
    if (link.title !== title) {
      link.title = title;
      this.args.onChange?.();
    }
  }

  @action
  updateHref(event) {
    this.args.link.href = event.target.value;
    this.validationError = null;
    this.args.onChange?.();
  }

  @action
  showTopicChooser() {
    this.choosingTopic = true;
  }

  @action
  selectTopic(topicId, topic) {
    if (!topic) {
      return;
    }
    Object.assign(this.args.link, topicLinkAttributes(topic));
    this.choosingTopic = false;
    this.validationError = null;
    this.args.onChange?.();
  }

  @action
  onKeydown(event) {
    if (event.isComposing) {
      return;
    }
    if (
      event.key === "Escape" ||
      (event.key === "Enter" &&
        event.target.matches(
          ".doc-category-index-editor__link-title, .doc-category-index-editor__link-url"
        ))
    ) {
      event.preventDefault();
      event.stopPropagation();
      this.#closeEditor({
        returnFocus: true,
        requireValid: event.key === "Enter",
      });
    }
  }

  #closeEditor({ returnFocus = false, requireValid = false } = {}) {
    this.finishTitle();
    this.validationError = this.#validateLink();
    if (!requireValid || !this.validationError) {
      this.#returnFocusToTitle = returnFocus;
      this.choosingTopic = false;
      this.editing = false;
    }
  }

  #validateLink() {
    if (!this.args.link.href?.trim()) {
      return i18n(
        "documentation.category_settings.sidebar_structure_editor.validation_empty_link_url"
      );
    }
    if (!this.args.link.title?.trim() && !this.isTopicLink) {
      return i18n(
        "documentation.category_settings.sidebar_structure_editor.validation_empty_link_title"
      );
    }
    return null;
  }

  <template>
    <div
      class={{dConcatClass
        "doc-category-index-editor__link-content"
        (if this.editing "--editing")
        (if this.validationError "--error")
      }}
      {{(if this.editing dCloseOnClickOutside)
        this.onOutsideClick
        (hash event="click")
      }}
    >
      {{#if @batchMode}}
        <label class="doc-category-index-editor__batch-checkbox">
          <input
            aria-label={{i18n
              "documentation.category_settings.sidebar_structure_editor.select_link"
              title=this.displayTitle
            }}
            checked={{@isSelected}}
            type="checkbox"
            {{on "click" @onToggleSelection}}
          />
        </label>
      {{/if}}

      {{#if this.editing}}
        {{! eslint-disable ember/template-no-invalid-interactive }}
        <div
          class="doc-category-index-editor__link-card --editing"
          {{on "keydown" this.onKeydown}}
        >
          <div class="doc-category-index-editor__link-edit-row">
            {{#let (uniqueId) as |titleInputId|}}
              <input
                aria-label={{i18n
                  "documentation.category_settings.sidebar_structure_editor.link_title_placeholder"
                }}
                class="doc-category-index-editor__link-title"
                id={{titleInputId}}
                placeholder={{or
                  @link.topicTitle
                  (i18n
                    "documentation.category_settings.sidebar_structure_editor.link_title_placeholder"
                  )
                }}
                type="text"
                value={{@link.title}}
                {{dAutoFocus selectText=true}}
                {{on "blur" this.finishTitle}}
                {{on "input" this.updateTitle}}
              />
              {{#if @controls.remove}}
                <div class="doc-category-index-editor__field-actions">
                  {{#if this.hasCustomTitle}}
                    <DButton
                      class="btn-flat btn-small"
                      @action={{fn this.resetTitle titleInputId}}
                      @icon="arrow-rotate-left"
                      @title="documentation.category_settings.sidebar_structure_editor.reset_title"
                    />
                  {{/if}}
                  <@controls.remove />
                </div>
              {{/if}}
            {{/let}}
          </div>

          {{#if this.validationError}}
            <div class="doc-category-index-editor__validation-error">
              {{icon "triangle-exclamation"}}
              {{this.validationError}}
            </div>
          {{/if}}

          <div class="doc-category-index-editor__link-edit-row">
            {{#if this.showsTopicChooser}}
              <DocCategoryTopicChooser
                @content={{array (hash id=@link.topic_id title=@link.href)}}
                @nameProperty="title"
                @onChange={{this.selectTopic}}
                @options={{hash
                  additionalFilters=@searchFilters
                  autoInsertNoneItem=false
                  clearable=false
                  docCategoryId=@categoryId
                  none="documentation.category_settings.sidebar_structure_editor.select_topic"
                }}
                @value={{@link.topic_id}}
              />
            {{else}}
              <input
                aria-label={{i18n
                  "documentation.category_settings.sidebar_structure_editor.link_url_placeholder"
                }}
                class="doc-category-index-editor__link-url"
                placeholder={{i18n
                  "documentation.category_settings.sidebar_structure_editor.link_url_placeholder"
                }}
                type="text"
                value={{@link.href}}
                {{on "input" this.updateHref}}
              />
            {{/if}}
          </div>

          <div class="doc-category-index-editor__link-edit-actions">
            {{#if this.showsTopicChooser}}
              <DButton
                class="btn-default btn-small"
                @action={{this.switchToManualLink}}
                @icon="link"
                @label="documentation.category_settings.sidebar_structure_editor.switch_to_url"
              />
            {{else if @categoryId}}
              <DButton
                class="btn-default btn-small"
                @action={{this.showTopicChooser}}
                @icon="file"
                @label="documentation.category_settings.sidebar_structure_editor.switch_to_topic"
              />
            {{/if}}
            <LinkStatus
              @duplicate={{this.isDuplicate}}
              @hasCustomTitle={{this.hasCustomTitle}}
              @topicTitle={{@link.topicTitle}}
            />
          </div>
        </div>
        {{! eslint-enable ember/template-no-invalid-interactive }}
      {{else}}
        <div
          class={{dConcatClass
            "doc-category-index-editor__link-card"
            (if @isSelected "--selected")
            (if this.validationError "--error")
          }}
          {{(if @batchMode dDragAndDropTarget)
            accepts=LINK_DRAG_TYPE
            acceptsSelf=false
            canDrop=this.canDropBatchLinks
            onDrop=this.onBatchRowDrop
          }}
        >
          {{#let (uniqueId) as |editButtonId|}}
            {{#if @batchMode}}
              <LinkCardLabel @link={{@link}} @title={{this.displayTitle}} />
            {{else}}
              <DButton
                aria-description={{this.validationError}}
                aria-invalid={{if this.validationError "true"}}
                class="btn-transparent doc-category-index-editor__edit-link"
                id={{editButtonId}}
                @action={{this.enterEdit}}
                @translatedAriaLabel={{this.editLabel}}
                @translatedTitle={{this.editLabel}}
                {{didInsert this.focusTitleAfterEdit}}
              >
                {{#if this.validationError}}
                  {{icon "triangle-exclamation"}}
                {{/if}}
                <LinkCardLabel @link={{@link}} @title={{this.displayTitle}} />
              </DButton>
            {{/if}}
            <LinkStatus
              @duplicate={{this.isDuplicate}}
              @editButtonId={{unless @batchMode editButtonId}}
              @hasCustomTitle={{this.hasCustomTitle}}
              @topicTitle={{@link.topicTitle}}
            />
          {{/let}}
          {{#if @controls.remove}}
            <@controls.remove class="doc-category-index-editor__remove" />
          {{/if}}
        </div>
      {{/if}}

      {{#if @controls.handle}}
        <@controls.handle class="doc-category-index-editor__drag-handle" />
      {{/if}}
    </div>
  </template>
}
