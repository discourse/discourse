import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { fn, hash } from "@ember/helper";
import { on } from "@ember/modifier";
import { action } from "@ember/object";
import { trackedObject } from "@ember/reactive/collections";
import DButton from "discourse/ui-kit/d-button";
import DComboButton from "discourse/ui-kit/d-combo-button";
import DDropdownMenu from "discourse/ui-kit/d-dropdown-menu";
import DReorderableList from "discourse/ui-kit/d-reorderable-list";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import icon from "discourse/ui-kit/helpers/d-icon";
import dAutoFocus from "discourse/ui-kit/modifiers/d-auto-focus";
import dDragAndDropTarget from "discourse/ui-kit/modifiers/d-drag-and-drop-target";
import dDragDwell from "discourse/ui-kit/modifiers/d-drag-dwell";
import { i18n } from "discourse-i18n";
import {
  MAX_LINKS_PER_SECTION,
  MAX_SECTION_DEPTH,
} from "../../lib/constants.js";
import { isIndexSection, sectionLinks } from "../../lib/doc-index-tree.js";
import DocCategoryTopicChooser from "../doc-category-topic-chooser.js";
import { IndexEditorLink, LINK_DRAG_TYPE } from "./link.gjs";

/** What a dragged batch selection of sections publishes. */
export const SECTION_DRAG_TYPE = "doc-index-section";

export class IndexEditorSection extends Component {
  @tracked titleValidationError = null;

  @tracked showingTopicChooser = false;

  @tracked topicChooserContent = [];

  #addMenuApi = null;

  #isNew = false;

  @tracked _editSectionTitle;

  constructor() {
    super(...arguments);
    // New sections with empty title auto-enter title edit mode,
    // but the first section is allowed to have an empty title
    if (this.editingTitle) {
      this.#isNew = !this.args.section.title;
      this._editSectionTitle = this.args.section.title || "";
    }
  }

  /**
   * Held on the section rather than here, so the editor can open one it has
   * just sent a link into. Never serialized: the writer names its fields.
   */
  get collapsed() {
    return !!this.args.section.collapsed;
  }

  set collapsed(value) {
    this.args.section.collapsed = value;
  }

  get editingTitle() {
    return !!this.args.section.isEditingTitle;
  }

  set editingTitle(value) {
    this.args.section.isEditingTitle = value;
  }

  get linkLimitReached() {
    return this.linkCount >= MAX_LINKS_PER_SECTION;
  }

  get linkLimitMessage() {
    return i18n(
      "doc_categories.category_settings.sidebar_structure_editor.link_limit",
      {
        count: MAX_LINKS_PER_SECTION,
      }
    );
  }

  get linkCount() {
    return sectionLinks(this.args.section).length;
  }

  /**
   * Whether the section's body has to show a drop slot of its own. A section
   * with no links has no row to aim at, so the body is what a batch lands on,
   * and in batch mode the links list that would otherwise mark itself as an
   * empty drop target is switched off. Without a slot the body has no height,
   * leaving a live target nothing can be dropped onto.
   */
  get showsBatchDropSlot() {
    return this.args.batchMode && this.linkCount === 0;
  }

  get hasDuplicateLinks() {
    return sectionLinks(this.args.section).some((link) =>
      this.args.duplicateHrefs?.has(link.href)
    );
  }

  get hasSubsections() {
    return this.args.section.items.some(isIndexSection);
  }

  get depthLimitReached() {
    return this.args.sectionDepth(this.args.section) >= MAX_SECTION_DEPTH;
  }

  get depthLimitMessage() {
    return i18n(
      "doc_categories.category_settings.sidebar_structure_editor.section_depth_limit",
      {
        count: MAX_SECTION_DEPTH,
      }
    );
  }

  get isFirstSection() {
    return (
      this.args.isFirstSection?.(this.args.section) && !this.hasSubsections
    );
  }

  get missingTitleError() {
    if (
      this.editingTitle ||
      this.args.section.title?.trim() ||
      this.isFirstSection
    ) {
      return null;
    }
    return i18n(
      "doc_categories.category_settings.sidebar_structure_editor.validation_empty_section_title"
    );
  }

  get isDuplicateTitle() {
    return this.args.duplicateTitles?.has(
      this.args.section.title?.toLowerCase()
    );
  }

  get displayTitle() {
    if (this.args.section.title) {
      return this.args.section.title;
    }

    if (this.isFirstSection) {
      return i18n(
        "doc_categories.category_settings.sidebar_structure_editor.first_section_no_title"
      );
    }

    return i18n(
      "doc_categories.category_settings.sidebar_structure_editor.section_title_placeholder"
    );
  }

  get canDropBatchSectionsInside() {
    return (
      this.canDropBatchSections() && this.args.canAddChild(this.args.section)
    );
  }

  @action
  enterTitleEdit() {
    this._editSectionTitle = this.args.section.title;
    this.editingTitle = true;
  }

  @action
  confirmTitleEdit() {
    if (!this._editSectionTitle?.trim() && !this.isFirstSection) {
      this.titleValidationError = i18n(
        "doc_categories.category_settings.sidebar_structure_editor.validation_empty_section_title"
      );
      return;
    }
    this.titleValidationError = null;
    this.args.section.title = this._editSectionTitle?.trim() || "";
    this.args.onChange?.();
    this.#isNew = false;
    this.editingTitle = false;
  }

  @action
  cancelTitleEdit() {
    this.titleValidationError = null;
    if (this.#isNew) {
      this.editingTitle = false;
      this.args.onCancelNew?.(this.args.section);
      return;
    }
    this.editingTitle = false;
  }

  @action
  onTitleKeydown(event) {
    if (event.key === "Enter") {
      event.preventDefault();
      this.confirmTitleEdit();
    } else if (event.key === "Escape") {
      event.preventDefault();
      this.cancelTitleEdit();
    }
  }

  @action
  updateTitle(event) {
    this._editSectionTitle = event.target.value;
  }

  @action
  toggleCollapsed() {
    this.collapsed = !this.collapsed;
  }

  /**
   * Opens a collapsed section once a drag has dwelled over it, so its rows can
   * be aimed at. Never re-collapsed: the reader was heading in.
   */
  @action
  expandForDrag() {
    this.collapsed = false;
  }

  /** Whether a batch selection of sections may land on this one. */
  @action
  canDropBatchSections() {
    return this.args.batchMode && this.args.batchDragType === "sections";
  }

  /**
   * Whether a batch selection of links may land in this section's body. Only
   * the batch path asks: an ordinary link aims at a row, or at the links list
   * itself when the section has none.
   */
  @action
  canDropBatchLinks() {
    return this.args.batchMode && this.args.batchDragType === "items";
  }

  @action
  onBatchSectionDrop({ position }) {
    this.args.onBatchSectionDrop(this.args.section, position === "before");
  }

  @action
  onBatchSectionDropInside() {
    this.args.onBatchSectionDropInside(this.args.section);
  }

  @action
  onBatchLinkDrop() {
    this.args.onBatchItemDrop(null, this.args.section, false);
  }

  @action
  registerAddMenuApi(api) {
    this.#addMenuApi = api;
  }

  @action
  addManualLink() {
    if (this.linkLimitReached) {
      return;
    }
    this.args.section.items.push(
      trackedObject({
        title: "",
        href: "",
        type: "manual",
        isEditing: true,
      })
    );
    this.collapsed = false;
    this.args.onChange?.();
  }

  @action
  showTopicChooser() {
    if (this.linkLimitReached) {
      return;
    }
    this.showingTopicChooser = true;
    this.collapsed = false;
  }

  @action
  onAddTopic(topicId, topic) {
    if (!topic || this.linkLimitReached) {
      return;
    }
    const topicTitle = topic.title || topic.fancy_title;
    this.args.section.items.push(
      trackedObject({
        title: topicTitle,
        href: `/t/${topic.slug}/${topic.id}`,
        type: "topic",
        topic_id: topic.id,
        topicTitle,
        autoTitle: true,
      })
    );
    this.topicChooserContent = [];
    this.showingTopicChooser = false;
    this.args.onChange?.();
  }

  @action
  cancelTopicChooser() {
    this.showingTopicChooser = false;
  }

  @action
  reviewUnindexedTopics() {
    this.#addMenuApi?.close();
    this.args.onReviewUnindexedTopics?.(this.args.section);
  }

  @action
  removeLink(link) {
    const idx = this.args.section.items.indexOf(link);
    if (idx !== -1) {
      this.args.section.items.splice(idx, 1);
    }
    this.args.onChange?.();
  }

  /** What to call a link: its own title, or the placeholder standing for one. */
  @action
  itemLabel(link) {
    if (isIndexSection(link)) {
      return this.args.sectionPath(link);
    }
    return (
      link.title ||
      i18n(
        "doc_categories.category_settings.sidebar_structure_editor.link_title_placeholder"
      )
    );
  }

  /**
   * The row class, carrying the duplicate mark. On the row element rather than
   * inside it, because that element is the list's and the mark applies to the
   * whole row.
   */
  @action
  itemRowClass(link) {
    if (isIndexSection(link)) {
      return "doc-category-index-editor__section-row";
    }
    return this.args.duplicateHrefs?.has(link.href)
      ? "doc-category-index-editor__link --duplicate"
      : "doc-category-index-editor__link";
  }

  @action
  removeItem(item) {
    return isIndexSection(item)
      ? this.args.onRemoveSection(item)
      : this.removeLink(item);
  }

  <template>
    {{! The row element belongs to the list: it carries the drag registration,
        the class and the keyed identity, and this fills it. }}
    {{#if @batchMode}}
      <label class="doc-category-index-editor__batch-checkbox">
        <input
          checked={{@isSectionSelected @section}}
          type="checkbox"
          {{on "click" (fn @toggleSectionSelection @section)}}
        />
      </label>
    {{else if @controls.handle}}
      {{! On every viewport, unlike the grip it replaces: it is the menu
          trigger and the keyboard path as well as the drag, so hiding it
          where a drag is impractical would remove the reorder entirely. }}
      <@controls.handle class="doc-category-index-editor__drag-handle" />
    {{/if}}

    <div
      class={{dConcatClass
        "doc-category-index-editor__section"
        (if (@isSectionSelected @section) "--selected")
        (if this.hasSubsections "--has-subsections")
        (if (@canMoveOut @section) "--nested")
        (if (or this.titleValidationError this.missingTitleError) "--error")
      }}
      data-doc-index-section={{@sectionUid}}
      {{! A batch selection of sections lands here rather than on the row: the
            row belongs to the list, which is switched off in batch mode. }}
      {{dDragAndDropTarget
        accepts=SECTION_DRAG_TYPE
        acceptsSelf=false
        canDrop=this.canDropBatchSections
        onDrop=this.onBatchSectionDrop
      }}
      {{! A collapsed section has no rows on screen to aim at, so a link held
            over it opens it. The dwell owns the wait and the cancelling. }}
      {{dDragDwell types=@group.token onDwell=this.expandForDrag}}
    >
      <div class="doc-category-index-editor__section-header">
        <DButton
          class="btn-flat btn-small doc-category-index-editor__collapse-btn"
          @action={{this.toggleCollapsed}}
          @icon={{if this.collapsed "angle-right" "angle-down"}}
        />

        {{#if this.editingTitle}}
          <input
            class="doc-category-index-editor__section-title"
            placeholder={{i18n
              "doc_categories.category_settings.sidebar_structure_editor.section_title_placeholder"
            }}
            type="text"
            value={{this._editSectionTitle}}
            {{dAutoFocus selectText=true}}
            {{on "input" this.updateTitle}}
            {{on "keydown" this.onTitleKeydown}}
          />
          <DButton
            class="btn-flat btn-small doc-category-index-editor__confirm-title-btn"
            @action={{this.confirmTitleEdit}}
            @icon="check"
            @title="doc_categories.category_settings.sidebar_structure_editor.confirm_edit"
          />
          <DButton
            class="btn-flat btn-small doc-category-index-editor__cancel-title-btn"
            @action={{this.cancelTitleEdit}}
            @icon="xmark"
            @title="cancel"
          />
        {{else}}
          {{! eslint-disable ember/template-no-invalid-interactive }}
          <span
            class={{dConcatClass
              "doc-category-index-editor__section-title-label"
              (unless @section.title "--placeholder")
            }}
            {{on "dblclick" this.enterTitleEdit}}
          >
            {{this.displayTitle}}
          </span>
        {{/if}}

        {{#if this.isDuplicateTitle}}
          <span
            class="doc-category-index-editor__duplicate-icon"
            title={{i18n
              "doc_categories.category_settings.sidebar_structure_editor.duplicate_title_warning"
            }}
          >
            {{icon "triangle-exclamation"}}
          </span>
        {{/if}}

        {{#if this.collapsed}}
          {{#if this.hasDuplicateLinks}}
            <span
              class="doc-category-index-editor__duplicate-icon"
              title={{i18n
                "doc_categories.category_settings.sidebar_structure_editor.duplicate_warning"
              }}
            >
              {{icon "triangle-exclamation"}}
            </span>
          {{/if}}
          <span class="doc-category-index-editor__link-count">
            {{this.linkCount}}
          </span>
        {{/if}}

        {{#if @batchMode}}
          <DButton
            class="btn-flat btn-small"
            @action={{fn @selectAllInSection @section}}
            @icon="check-double"
            @title="doc_categories.category_settings.sidebar_structure_editor.batch_select_all"
          />
          <DButton
            class="btn-flat btn-small"
            @action={{fn @invertSelectionInSection @section}}
            @icon="right-left"
            @title="doc_categories.category_settings.sidebar_structure_editor.batch_invert"
          />
          <DButton
            class="btn-flat btn-small"
            @action={{fn @clearAllInSection @section}}
            @icon="eraser"
            @title="doc_categories.category_settings.sidebar_structure_editor.batch_clear_selection"
          />
        {{else}}{{#unless this.editingTitle}}
            <DButton
              class="btn-flat btn-small doc-category-index-editor__edit-btn"
              @action={{this.enterTitleEdit}}
              @icon="pencil"
              @title="doc_categories.category_settings.sidebar_structure_editor.edit_section_title"
            />
            {{#if (@canMoveOut @section)}}
              <DButton
                class="btn-flat btn-small doc-category-index-editor__move-out"
                @action={{fn @onMoveOut @section}}
                @icon="arrow-turn-up"
                @title="doc_categories.category_settings.sidebar_structure_editor.move_section_out"
              />
            {{/if}}
            {{#if @controls.remove}}
              <@controls.remove
                class="btn-flat btn-small doc-category-index-editor__remove-btn"
              />
            {{/if}}
          {{/unless}}{{/if}}
      </div>

      {{#if (or this.titleValidationError this.missingTitleError)}}
        <div class="doc-category-index-editor__validation-error">
          {{icon "triangle-exclamation"}}
          {{or this.titleValidationError this.missingTitleError}}
        </div>
      {{/if}}

      {{! A batch selection lands in the section as a whole; a single link
            aims at a row, or at the links list itself when there are none.
            Fixed to `before` rather than left to resolve, so the whole body
            reads as the target while the line stays where the links will go. }}
      <div
        aria-hidden={{if this.collapsed "true"}}
        class={{dConcatClass
          "doc-category-index-editor__section-body"
          (if this.collapsed "--collapsed")
          (if this.showsBatchDropSlot "--batch-drop-slot")
        }}
        {{dDragAndDropTarget
          accepts=LINK_DRAG_TYPE
          position="before"
          canDrop=this.canDropBatchLinks
          onDrop=this.onBatchLinkDrop
        }}
      >
        {{! Rendered even while collapsed, so the section stays a registered
              member of the group and keeps standing as a destination in every
              other section's move menu. The body is what hides it. }}
        {{#if this.canDropBatchSectionsInside}}
          <div
            class="doc-category-index-editor__batch-section-drop"
            {{dDragAndDropTarget
              accepts=SECTION_DRAG_TYPE
              position="inside"
              onDrop=this.onBatchSectionDropInside
            }}
          >
            {{i18n
              "doc_categories.category_settings.sidebar_structure_editor.drop_sections_inside"
            }}
          </div>
        {{/if}}
        <div class="doc-category-index-editor__links">
          <DReorderableList
            class="doc-category-index-editor__link-list"
            @controls="manual"
            @disabled={{@batchMode}}
            @group={{@group}}
            @items={{@section.items}}
            @itemTag="div"
            @label={{this.itemLabel}}
            @listId={{@sectionUid}}
            @listLabel={{@sectionPath @section}}
            @onRemove={{this.removeItem}}
            @removeIcon="trash-can"
            @rowClass={{this.itemRowClass}}
            @spill={{true}}
            @tag="div"
          >
            <:row as |item controls|>
              {{#if (isIndexSection item)}}
                {{yield item controls}}
              {{else}}
                <IndexEditorLink
                  @batchMode={{@batchMode}}
                  @categoryId={{@categoryId}}
                  @controls={{controls}}
                  @duplicateHrefs={{@duplicateHrefs}}
                  @isBatchDraggingItems={{and
                    @isBatchDragging
                    (eq @batchDragType "items")
                  }}
                  @isSelected={{@isItemSelected item}}
                  @link={{item}}
                  @onBatchItemDrop={{@onBatchItemDrop}}
                  @onChange={{@onChange}}
                  @onToggleSelection={{fn @toggleItemSelection item}}
                  @searchFilters={{@searchFilters}}
                  @section={{@section}}
                />
              {{/if}}
            </:row>
          </DReorderableList>

        </div>

        {{#unless this.collapsed}}
          {{#if
            (and
              this.showingTopicChooser
              (not @batchMode)
              (not this.linkLimitReached)
            )
          }}
            <div class="doc-category-index-editor__inline-topic-chooser">
              <div class="doc-category-index-editor__link-card --adding">
                <DocCategoryTopicChooser
                  @content={{this.topicChooserContent}}
                  @onChange={{this.onAddTopic}}
                  @options={{hash
                    additionalFilters=@searchFilters
                    docCategoryId=@categoryId
                    none="doc_categories.category_settings.sidebar_structure_editor.select_topic"
                  }}
                  @value={{null}}
                />
                <DButton
                  class="btn-flat btn-small"
                  @action={{this.cancelTopicChooser}}
                  @icon="xmark"
                />
              </div>
            </div>
          {{/if}}

          {{#unless @batchMode}}
            <div class="doc-category-index-editor__section-actions">
              <DComboButton @hasMenu={{true}}>
                <:default as |combo|>
                  <combo.Button
                    class="btn-default btn-small"
                    @action={{this.showTopicChooser}}
                    @disabled={{this.linkLimitReached}}
                    @icon="plus"
                    @label="doc_categories.category_settings.sidebar_structure_editor.add_topic"
                  />
                  <combo.Menu
                    class="btn-default btn-small"
                    @identifier="section-add-menu"
                    @onRegisterApi={{this.registerAddMenuApi}}
                  >
                    <DDropdownMenu as |dropdown|>
                      <dropdown.item>
                        <DButton
                          class="btn-transparent"
                          @action={{this.addManualLink}}
                          @disabled={{this.linkLimitReached}}
                          @icon="link"
                          @label="doc_categories.category_settings.sidebar_structure_editor.add_link"
                        />
                      </dropdown.item>
                      <dropdown.divider />
                      <dropdown.item>
                        <DButton
                          class="btn-transparent doc-category-index-editor__review-section-topics"
                          @action={{this.reviewUnindexedTopics}}
                          @icon="list-check"
                          @label="doc_categories.category_settings.sidebar_structure_editor.add_missing_topics"
                        />
                      </dropdown.item>
                    </DDropdownMenu>
                  </combo.Menu>
                </:default>
              </DComboButton>
              {{#if (@canAddChild @section)}}
                <DButton
                  class="btn-default btn-small doc-category-index-editor__add-subsection"
                  @action={{fn @onAddSection @section}}
                  @disabled={{@sectionLimitReached}}
                  @icon="plus"
                  @label="doc_categories.category_settings.sidebar_structure_editor.add_subsection"
                />
              {{else if this.depthLimitReached}}
                <span class="doc-category-index-editor__capacity-message">
                  {{this.depthLimitMessage}}
                </span>
              {{/if}}
              {{#if this.linkLimitReached}}
                <span class="doc-category-index-editor__capacity-message">
                  {{this.linkLimitMessage}}
                </span>
              {{/if}}
            </div>
          {{/unless}}
        {{/unless}}
      </div>
    </div>
  </template>
}
