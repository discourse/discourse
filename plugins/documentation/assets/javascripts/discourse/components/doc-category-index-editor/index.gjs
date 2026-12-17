import Component from "@glimmer/component";
import { cached, tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import {
  trackedArray,
  trackedObject,
  trackedSet,
} from "@ember/reactive/collections";
import { schedule } from "@ember/runloop";
import { service } from "@ember/service";
import { bind } from "discourse/lib/decorators";
import DButton from "discourse/ui-kit/d-button";
import DConditionalInElement from "discourse/ui-kit/d-conditional-in-element";
import DDragHandle from "discourse/ui-kit/d-drag-handle";
import DEmptyState from "discourse/ui-kit/d-empty-state";
import DReorderableList from "discourse/ui-kit/d-reorderable-list";
import DReorderableListGroup from "discourse/ui-kit/d-reorderable-list-group";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import icon from "discourse/ui-kit/helpers/d-icon";
import dDragAndDropAutoScroll from "discourse/ui-kit/modifiers/d-drag-and-drop-auto-scroll";
import dDragAndDropSource from "discourse/ui-kit/modifiers/d-drag-and-drop-source";
import { i18n } from "discourse-i18n";
import {
  MAX_LINKS_PER_SECTION,
  MAX_SECTION_DEPTH,
  MAX_SECTIONS,
} from "../../lib/constants.js";
import {
  isIndexSection,
  sectionEntries,
  sectionHeight,
  sectionLinkCount,
  sectionLinks,
  sidebarLinkUrl,
  topicLinkAttributes,
} from "../../lib/doc-index-tree.js";
import {
  draftTopicIds,
  draftTopicReferences,
  UnindexedTopicsCounter,
} from "../../lib/doc-index-unindexed-topics.js";
import validateDocIndexSections from "../../lib/doc-index-validation.js";
import {
  NEW_SECTION,
  nextSectionTitle,
} from "../../lib/sidebar-organization.js";
import compactDraggedSections from "../../modifiers/compact-dragged-sections.js";
import AddAllTopicsModal from "./add-all-topics-modal.gjs";
import { LINK_DRAG_TYPE } from "./link.gjs";
import MoveSelectionModal from "./move-selection-modal.gjs";
import { IndexEditorSection, SECTION_DRAG_TYPE } from "./section.gjs";
import UnindexedTopicsModal from "./unindexed-topics-modal.gjs";

const ROOT_LIST = "doc-index-root";

/** Unsaved sections need distinct IDs in the reorderable group. */
const SECTION_UIDS = new WeakMap();
let nextSectionUid = 0;

function sectionUid(section) {
  let uid = SECTION_UIDS.get(section);
  if (!uid) {
    uid = `doc-index-section-${nextSectionUid++}`;
    SECTION_UIDS.set(section, uid);
  }
  return uid;
}

function previewSection(section) {
  return {
    type: "section",
    get text() {
      return section.title;
    },
    get items() {
      return section.items.flatMap((item) => {
        if (isIndexSection(item)) {
          return [previewSection(item)];
        }
        const text = item.title?.trim() || item.topicTitle;
        const href = item.href?.trim();
        return text && href && URL.canParse(href, window.location.href)
          ? [{ type: "link", text, href }]
          : [];
      });
    },
  };
}

function editorGroup(group, editor) {
  return {
    ...group,
    registerMember(member) {
      return group.registerMember({
        ...member,
        // Read from the editor to avoid tracking child render arguments in the parent list.
        disabled: () => editor.batchMode,
        listLabel: () => editor.listLabel(member.listId),
      });
    },
  };
}

const SectionRow = <template>
  <IndexEditorSection
    @batchDragType={{@editor.batchDragType}}
    @batchMode={{@editor.batchMode}}
    @canAddChild={{@editor.canAddChild}}
    @canNestSelectedSections={{@editor.canNestSelectedSections}}
    @categoryId={{@categoryId}}
    @clearAllInSection={{@editor.clearAllInSection}}
    @controls={{@controls}}
    @duplicateTitles={{@editor.duplicateTitles}}
    @group={{@group}}
    @isAutoIndexSection={{@editor.isAutoIndexSection @section}}
    @isBatchDragging={{@editor.isBatchDragging}}
    @isDuplicateHref={{@editor.isDuplicateHref}}
    @isFirstSection={{@editor.isFirstSection}}
    @isItemSelected={{@editor.isItemSelected}}
    @isSectionSelected={{@editor.isSectionSelected}}
    @onAddSection={{@editor.addSection}}
    @onBatchItemDrop={{@editor.batchReorderItems}}
    @onBatchSectionDrop={{@editor.batchReorderSections}}
    @onBatchSectionDropInside={{@editor.batchMoveSectionsInside}}
    @onCancelNew={{@editor.discardSection}}
    @onChange={{@editor._saveToTransientData}}
    @onRemoveSection={{@editor.removeSection}}
    @onReviewUnindexedTopics={{if
      @editor.canReviewUnindexedTopics
      @editor.reviewUnindexedTopics
    }}
    @searchFilters={{@editor.searchFilters}}
    @section={{@section}}
    @sectionLabel={{@editor.sectionLabel}}
    @sectionLimitReached={{@editor.sectionLimitReached}}
    @sectionPath={{@editor.sectionPath}}
    @sectionUid={{sectionUid @section}}
    @selectAllInSection={{@editor.selectAllInSection}}
    @toggleItemSelection={{@editor.toggleItemSelection}}
    @toggleSectionSelection={{@editor.toggleSectionSelection}}
    as |child controls|
  >
    <SectionRow
      @categoryId={{@categoryId}}
      @controls={{controls}}
      @editor={{@editor}}
      @group={{@group}}
      @section={{child}}
    />
  </IndexEditorSection>
</template>;

export default class DocCategoryIndexEditor extends Component {
  @service a11y;
  @service dialog;
  @service modal;
  @service toasts;

  @tracked sections = trackedArray(this.#initSections());
  @tracked batchMode = false;
  @tracked isBatchDragging = false;
  @tracked batchDragType = null;

  selectedItems = trackedSet();
  selectedSections = trackedSet();

  #additionToast = null;
  #unindexedCounter = new UnindexedTopicsCounter(this.args.categoryId);
  #lastDestination = null;
  @tracked _hasLocalChanges = false;

  constructor() {
    super(...arguments);
    schedule("afterRender", () => {
      if (!this.isDestroying) {
        this.args.onRegisterEditor?.(this);
      }
    });
    this.args.registerAfterReset?.(() => {
      if (this.isDestroying) {
        return;
      }
      this.sections = trackedArray(this.#initSectionsFromModel());
      this.batchMode = false;
      this.selectedItems.clear();
      this.selectedSections.clear();
      this.#dismissAdditionToast();
      this._hasLocalChanges = false;
      this.#refreshUnindexedCount({ force: true, immediate: true });
    });
    this.#refreshUnindexedCount({ immediate: true });
  }

  willDestroy() {
    super.willDestroy();
    this.#dismissAdditionToast();
    this.#unindexedCounter.teardown();
  }

  @cached
  get entries() {
    return [...sectionEntries(this.sections)];
  }

  get allSections() {
    return this.entries.map(({ section }) => section);
  }

  get unindexedDestinations() {
    const destinations = this.entries.map(({ section, ancestors }) => ({
      value: this.#destinationValue(section),
      label: this.#sectionLabel(section),
      depth: ancestors.length,
      path: this.sectionPath(section, ancestors),
      linkCount: sectionLinkCount(section),
    }));

    if (!this.sectionLimitReached) {
      destinations.push({
        value: NEW_SECTION,
        label: i18n(
          "documentation.category_settings.sidebar_structure_editor.unindexed_topics.new_section",
          { title: this.#newSectionTitle() }
        ),
        linkCount: 0,
      });
    }
    return destinations;
  }

  get allSectionsExpanded() {
    return this.allSections.every((section) => !section.collapsed);
  }

  get toggleAllSectionsIcon() {
    return this.allSectionsExpanded ? "angles-up" : "angles-down";
  }

  get toggleAllSectionsTitle() {
    return this.allSectionsExpanded
      ? "sidebar.collapse_all_sections"
      : "sidebar.expand_all_sections";
  }

  get sectionLimitReached() {
    return this.entries.length >= MAX_SECTIONS;
  }

  get sectionLimitMessage() {
    return i18n(
      "documentation.category_settings.sidebar_structure_editor.section_limit",
      {
        count: MAX_SECTIONS,
      }
    );
  }

  @cached
  get previewSections() {
    return this.sections.map(previewSection);
  }

  get serializedSections() {
    const serialized = this.#serializeSections();
    return serialized.length > 0 ? JSON.stringify(serialized) : null;
  }

  get searchFilters() {
    if (!this.args.categoryId) {
      return "in:title include:unlisted";
    }
    return `in:title include:unlisted category:=${this.args.categoryId}`;
  }

  get editingCount() {
    let count = 0;
    for (const section of this.allSections) {
      for (const link of sectionLinks(section)) {
        if (link.isEditing) {
          count++;
        }
      }
    }
    return count;
  }

  @cached
  get validationErrors() {
    // The server can return a saved section whose links are all hidden or absent.
    const emptySectionIds = new Set(
      (this.args.indexData ?? [])
        .filter((section) => section.id && section.links?.length === 0)
        .map((section) => section.id)
    );
    return validateDocIndexSections(this.sections, emptySectionIds);
  }

  @cached
  get duplicateHrefs() {
    const seen = new Set();
    const duplicates = new Set();
    for (const section of this.allSections) {
      for (const { href } of sectionLinks(section)) {
        const url = sidebarLinkUrl(href);
        if (!url) {
          continue;
        }
        if (seen.has(url)) {
          duplicates.add(url);
        }
        seen.add(url);
      }
    }
    return duplicates;
  }

  @cached
  get duplicateTitles() {
    const counts = new Map();
    for (const section of this.allSections) {
      const title = section.title?.toLowerCase();
      if (title) {
        counts.set(title, (counts.get(title) || 0) + 1);
      }
    }
    const dupes = new Set();
    for (const [title, count] of counts) {
      if (count > 1) {
        dupes.add(title);
      }
    }
    return dupes;
  }

  get topLevelLabel() {
    return i18n(
      "documentation.category_settings.sidebar_structure_editor.top_level"
    );
  }

  get showUnindexedTopics() {
    return (
      !this.batchMode &&
      (this.#unindexedCounter.count > 0 || this.onlySubcategoryTopics)
    );
  }

  get onlySubcategoryTopics() {
    return this.#unindexedCounter.subcategoryCount > 0;
  }

  get canReviewUnindexedTopics() {
    return this.showUnindexedTopics && !this.#unindexedCounter.isLoading;
  }

  get unindexedTopicsMessage() {
    if (this.#unindexedCounter.isLoading) {
      return i18n(
        "documentation.category_settings.sidebar_structure_editor.unindexed_topics.checking"
      );
    }
    if (this.onlySubcategoryTopics) {
      return i18n(
        "documentation.category_settings.sidebar_structure_editor.unindexed_topics.subcategory_count",
        { count: this.#unindexedCounter.subcategoryCount }
      );
    }
    return i18n(
      "documentation.category_settings.sidebar_structure_editor.unindexed_topics.count",
      { count: this.#unindexedCounter.count ?? 0 }
    );
  }

  get hasPendingChanges() {
    return (
      this._hasLocalChanges ||
      this.args.transientData?._docIndexEditorState != null
    );
  }

  get canToggleBatchMode() {
    if (this.editingCount > 0) {
      return false;
    }

    if (this.sections.length === 0) {
      return false;
    }

    if (this.entries.length === 1) {
      return sectionLinks(this.sections[0]).length > 1;
    }

    return true;
  }

  get selectionCount() {
    return this.selectedItems.size + this.selectedSections.size;
  }

  get hasSelection() {
    return this.selectionCount > 0;
  }

  get isMixedSelection() {
    return this.selectedItems.size > 0 && this.selectedSections.size > 0;
  }

  get canDragSelection() {
    return this.hasSelection && !this.isMixedSelection;
  }

  get selectionLabel() {
    const items = this.selectedItems.size;
    const sections = this.selectedSections.size;
    if (items > 0 && sections > 0) {
      return i18n(
        "documentation.category_settings.sidebar_structure_editor.batch_selected_mixed",
        { items, sections }
      );
    } else if (sections > 0) {
      return i18n(
        "documentation.category_settings.sidebar_structure_editor.batch_selected_sections",
        { count: sections }
      );
    }
    return i18n(
      "documentation.category_settings.sidebar_structure_editor.batch_selected_items",
      { count: items }
    );
  }

  get batchSourceType() {
    return this.selectedSections.size > 0 ? SECTION_DRAG_TYPE : LINK_DRAG_TYPE;
  }

  @cached
  get selectedSubtrees() {
    return this.entries
      .filter(
        ({ section, ancestors }) =>
          this.selectedSections.has(section) &&
          !ancestors.some((parent) => this.selectedSections.has(parent))
      )
      .map(({ section }) => section);
  }

  @cached
  get selectedRows() {
    if (this.selectedSections.size) {
      return this.selectedSubtrees;
    }
    return this.allSections.flatMap((section) =>
      sectionLinks(section).filter((link) => this.selectedItems.has(link))
    );
  }

  @bind
  isDuplicateHref(href) {
    return this.duplicateHrefs.has(sidebarLinkUrl(href));
  }

  @bind
  isFirstSection(section) {
    return this.sections.indexOf(section) === 0;
  }

  @bind
  discardSection(section) {
    this.#removeItem(this.#siblings(section), section);
    this._saveToTransientData();
  }

  @bind
  removeSection(section) {
    if (!section.items.length) {
      return this.discardSection(section);
    }

    return this.dialog.deleteConfirm({
      message: i18n(
        "documentation.category_settings.sidebar_structure_editor.confirm_remove_section"
      ),
      confirmButtonLabel:
        "documentation.category_settings.sidebar_structure_editor.remove_section",
      didConfirm: () => this.discardSection(section),
    });
  }

  @bind
  destinationTree(listIds) {
    const available = new Set(listIds);
    const branches = (items) =>
      items.filter(isIndexSection).flatMap((section) => {
        const id = sectionUid(section);
        const children = branches(section.items);
        const selectable = available.has(id);
        if (!selectable && !children.length) {
          return [];
        }
        return [
          {
            label: this.sectionLabel(section),
            listId: selectable ? id : undefined,
            children,
          },
        ];
      });
    const tree = branches(this.sections);
    if (available.has(ROOT_LIST)) {
      tree.unshift({ label: this.topLevelLabel, listId: ROOT_LIST });
    }
    return tree;
  }

  @bind
  canMoveTo(item, listId) {
    if (listId === ROOT_LIST) {
      return isIndexSection(item);
    }
    const destination = this.#sectionFor(listId);
    return (
      !!destination &&
      !this.#placementError(
        [item],
        destination,
        destination.items.includes(item)
          ? destination.items
          : [...destination.items, item]
      )
    );
  }

  @bind
  applyItemMove({
    item,
    fromList,
    toList,
    proposedFromItems,
    proposedToItems,
  }) {
    const from = this.#sectionFor(fromList);
    const to = this.#sectionFor(toList);
    if (!this.#canPlaceItems([item], to, proposedToItems)) {
      return false;
    }

    const sourceItems = from?.items ?? this.sections;
    sourceItems.splice(0, sourceItems.length, ...proposedFromItems);
    if (fromList !== toList) {
      const targetItems = to?.items ?? this.sections;
      targetItems.splice(0, targetItems.length, ...proposedToItems);
      this.#expandDestination(to);
    }
    this._saveToTransientData();
  }

  @bind
  isAutoIndexSection(section) {
    return (
      section.id != null &&
      section.id === this.args.category?.doc_index_auto_section_id
    );
  }

  @bind
  canAddChild(section) {
    return (
      !!section.title?.trim() &&
      !this.isAutoIndexSection(section) &&
      this.#sectionDepth(section) < MAX_SECTION_DEPTH
    );
  }

  @bind
  canNestSelectedSections(section) {
    return !this.#placementError(this.selectedSubtrees, section, section.items);
  }

  @bind
  sectionPath(section, ancestors = this.#ancestors(section)) {
    return [...ancestors, section]
      .map((entry) => this.#sectionLabel(entry))
      .join(" / ");
  }

  @bind
  sectionLabel(section) {
    return this.#sectionLabel(section);
  }

  @bind
  toggleItemSelection(link) {
    if (this.selectedItems.has(link)) {
      this.selectedItems.delete(link);
    } else {
      this.selectedItems.add(link);
    }
  }

  @bind
  toggleSectionSelection(section) {
    if (this.selectedSections.has(section)) {
      this.selectedSections.delete(section);
    } else {
      this.selectedSections.add(section);
    }
  }

  @bind
  isItemSelected(link) {
    return this.selectedItems.has(link);
  }

  @bind
  isSectionSelected(section) {
    return this.selectedSections.has(section);
  }

  @bind
  selectAllInSection(section) {
    for (const link of sectionLinks(section)) {
      this.selectedItems.add(link);
    }
  }

  @bind
  clearAllInSection(section) {
    for (const link of sectionLinks(section)) {
      this.selectedItems.delete(link);
    }
  }

  @bind
  batchReorderSections(targetSection, isAbove) {
    if (!this.selectedSections.has(targetSection)) {
      this.#moveItems(
        this.selectedSubtrees,
        this.#ancestors(targetSection).at(-1),
        targetSection,
        isAbove
      );
    }
    this.batchDragEnd();
  }

  @bind
  batchMoveSectionsInside(targetSection) {
    this.#moveItems(this.selectedSubtrees, targetSection);
    this.batchDragEnd();
  }

  @bind
  batchReorderItems(targetLink, targetSection, isAbove) {
    if (!this.selectedItems.has(targetLink)) {
      this.#moveItems(this.selectedRows, targetSection, targetLink, isAbove);
    }
    this.batchDragEnd();
  }

  @action
  moveSelection() {
    const rows = this.selectedRows;
    const candidates = this.selectedSections.size
      ? [null, ...this.allSections]
      : this.allSections;
    const destinations = candidates
      .map((section) => this.#batchDestination(rows, section))
      .filter(Boolean);
    this.modal.show(MoveSelectionModal, {
      model: {
        destinations,
        move: (destination, target) => {
          if (
            !this.isDestroying &&
            this.batchMode &&
            this.selectedRows === rows &&
            this.#moveItems(rows, destination.section, target, true)
          ) {
            this.a11y.announce(
              i18n("documentation.move_selection.moved", {
                destination: destination.section
                  ? this.sectionPath(destination.section)
                  : this.topLevelLabel,
              }),
              "polite"
            );
          }
        },
      },
    });
  }

  @action
  previewAllTopics() {
    this.modal.show(AddAllTopicsModal, { model: { editor: this } });
  }

  addTopicGroups(groups) {
    this.#dismissAdditionToast();
    for (const group of groups) {
      const items = group.topics.map((topic) =>
        trackedObject(topicLinkAttributes(topic))
      );
      this.sections.push(
        trackedObject({ title: group.label, items: trackedArray(items) })
      );
    }
    this._saveToTransientData();
  }

  @action
  reviewUnindexedTopics(section) {
    const preferred =
      [section, this.#lastDestination].find((candidate) =>
        this.allSections.includes(candidate)
      ) ?? this.allSections.at(-1);

    this.modal.show(UnindexedTopicsModal, {
      model: {
        categoryId: this.args.categoryId,
        destinations: this.unindexedDestinations,
        initialDestination: preferred
          ? this.#destinationValue(preferred)
          : NEW_SECTION,
        canIncludeSubcategories: !!this.args.category?.has_children,
        includeSubcategories: this.onlySubcategoryTopics,
        getReferences: () => draftTopicReferences(this.sections),
        addTopics: this.addUnindexedTopics,
      },
    });
  }

  @bind
  addUnindexedTopics({ topics, destination }) {
    let section = null;
    if (destination === NEW_SECTION) {
      if (this.entries.length >= MAX_SECTIONS) {
        return {
          error: i18n(
            "documentation.category_settings.sidebar_structure_editor.unindexed_topics.too_many_sections"
          ),
        };
      }
    } else {
      section = this.allSections.find(
        (candidate) => this.#destinationValue(candidate) === destination
      );
      if (!section) {
        return {
          error: i18n(
            "documentation.category_settings.sidebar_structure_editor.unindexed_topics.destination_missing"
          ),
        };
      }
    }

    const indexed = draftTopicIds(this.sections);
    const topicsToAdd = topics.filter((topic) => !indexed.has(topic.id));
    const room = Math.max(
      0,
      MAX_LINKS_PER_SECTION - (section ? sectionLinkCount(section) : 0)
    );
    if (topicsToAdd.length > room) {
      return {
        error: i18n(
          room === 0
            ? "documentation.category_settings.sidebar_structure_editor.unindexed_topics.section_full"
            : "documentation.category_settings.sidebar_structure_editor.unindexed_topics.section_room",
          {
            section: section
              ? this.#sectionLabel(section)
              : this.#newSectionTitle(),
            count: room,
          }
        ),
      };
    }
    if (topicsToAdd.length === 0) {
      return { added: 0 };
    }

    if (!section) {
      section = trackedObject({
        title: this.#newSectionTitle(),
        items: trackedArray([]),
      });
      this.sections.push(section);
    }

    const links = topicsToAdd.map((topic) =>
      trackedObject(topicLinkAttributes(topic))
    );
    section.items.push(...links);
    this.#expandDestination(section);
    this.#lastDestination = section;
    this._saveToTransientData();
    this.#additionToast = this.toasts.success({
      key: "doc-index-added-topics",
      duration: "long",
      data: {
        message: i18n(
          "documentation.category_settings.sidebar_structure_editor.unindexed_topics.added",
          { count: links.length, section: this.#sectionLabel(section) }
        ),
      },
    });

    return { added: links.length };
  }

  @action
  addSection(parent) {
    if (this.sectionLimitReached || (parent && !this.canAddChild(parent))) {
      return;
    }
    const items = parent?.items ?? this.sections;
    items.push(
      trackedObject({
        title: "",
        items: trackedArray([]),
        focusTitle: true,
      })
    );
    this._saveToTransientData();
  }

  @action
  toggleAllSections() {
    const collapse = this.allSectionsExpanded;
    this.allSections.forEach((section) => (section.collapsed = collapse));
  }

  @action
  toggleBatchMode() {
    this.batchMode = !this.batchMode;
    if (!this.batchMode) {
      this.selectedItems.clear();
      this.selectedSections.clear();
    }
  }

  @action
  clearSelection() {
    this.selectedItems.clear();
    this.selectedSections.clear();
  }

  @action
  selectAll() {
    if (this.selectedSections.size > 0) {
      for (const section of this.allSections) {
        this.selectedSections.add(section);
      }
    } else {
      for (const section of this.allSections) {
        for (const link of sectionLinks(section)) {
          this.selectedItems.add(link);
        }
      }
    }
  }

  @action
  invertSelection() {
    if (this.selectedSections.size > 0) {
      for (const section of this.allSections) {
        if (this.selectedSections.has(section)) {
          this.selectedSections.delete(section);
        } else {
          this.selectedSections.add(section);
        }
      }
    } else {
      for (const section of this.allSections) {
        for (const link of sectionLinks(section)) {
          if (this.selectedItems.has(link)) {
            this.selectedItems.delete(link);
          } else {
            this.selectedItems.add(link);
          }
        }
      }
    }
  }

  @action
  bulkDelete() {
    this.dialog.yesNoConfirm({
      message: i18n(
        "documentation.category_settings.sidebar_structure_editor.batch_delete_confirm"
      ),
      didConfirm: () => {
        for (const section of this.selectedSections) {
          this.#removeItem(this.#siblings(section), section);
        }
        for (const link of this.selectedItems) {
          for (const section of this.allSections) {
            const idx = section.items.indexOf(link);
            if (idx !== -1) {
              section.items.splice(idx, 1);
              break;
            }
          }
        }
        this.selectedItems.clear();
        this.selectedSections.clear();
        this._saveToTransientData();
      },
    });
  }

  @action
  canDragBatch() {
    return this.canDragSelection;
  }

  @action
  batchDragStart() {
    this.batchDragType = this.selectedSections.size > 0 ? "sections" : "items";
    this.isBatchDragging = true;
  }

  @action
  batchDragEnd() {
    this.isBatchDragging = false;
    this.batchDragType = null;
  }

  listLabel(listId) {
    if (listId === ROOT_LIST) {
      return this.topLevelLabel;
    }
    const section = this.#sectionFor(listId);
    return section ? this.sectionPath(section) : undefined;
  }

  #sectionFor(listId) {
    return this.allSections.find((section) => sectionUid(section) === listId);
  }

  #ancestors(section) {
    return (
      this.entries.find((entry) => entry.section === section)?.ancestors ?? []
    );
  }

  #sectionDepth(section) {
    return this.#ancestors(section).length + 1;
  }

  #siblings(section) {
    return this.#ancestors(section).at(-1)?.items ?? this.sections;
  }

  #removeItem(items, item) {
    const position = items.indexOf(item);
    if (position !== -1) {
      items.splice(position, 1);
    }
  }

  #expandDestination(section) {
    if (section) {
      for (const entry of [...this.#ancestors(section), section]) {
        entry.collapsed = false;
      }
    }
  }

  #batchDestination(rows, section) {
    const siblings = section?.items ?? this.sections;
    const selected =
      section && !this.selectedSections.size
        ? this.selectedItems
        : this.selectedSections;
    const remaining = siblings.filter((item) => !selected.has(item));
    if (
      section &&
      this.#placementError(rows, section, [...remaining, ...rows])
    ) {
      return;
    }
    const first = siblings.indexOf(rows[0]);
    const unchanged =
      first !== -1 &&
      rows.every((row, index) => siblings[first + index] === row)
        ? first
        : -1;
    const targets = [...remaining, null].filter(
      (_, index) =>
        index !== unchanged &&
        (section ||
          !this.#placementError(rows, null, [
            ...remaining.slice(0, index),
            ...rows,
            ...remaining.slice(index),
          ]))
    );
    if (targets.length) {
      const parent = section && this.#ancestors(section).at(-1);
      return {
        section,
        label: section ? this.sectionLabel(section) : this.topLevelLabel,
        parentLabel: parent && this.sectionPath(parent),
        targets,
      };
    }
  }

  #canPlaceItems(items, destination, proposedItems) {
    const error = this.#placementError(items, destination, proposedItems);
    if (!error) {
      return true;
    }
    if (error === "link_limit") {
      this.#showLinkLimit();
    } else {
      this.#showMoveError(error);
    }
    return false;
  }

  #placementError(items, destination, proposedItems) {
    const sections = items.filter(isIndexSection);
    if (!destination && sections.length !== items.length) {
      return "move_link_to_section";
    }

    if (
      destination &&
      sectionLinkCount(destination, proposedItems) > MAX_LINKS_PER_SECTION
    ) {
      return "link_limit";
    }

    if (destination && sections.length > 0) {
      if (
        this.isAutoIndexSection(destination) ||
        sections.some(this.isAutoIndexSection)
      ) {
        return "automatic_section_placement";
      }
      const ancestors = [...this.#ancestors(destination), destination];
      if (
        !destination.title?.trim() ||
        sections.some(
          (section) => !section.title?.trim() || ancestors.includes(section)
        )
      ) {
        return "invalid_section_destination";
      }
      if (
        sections.some(
          (section) =>
            ancestors.length + sectionHeight(section) > MAX_SECTION_DEPTH
        )
      ) {
        return "section_depth_limit";
      }
    }

    if (
      !destination &&
      proposedItems.some(
        (section, position) => position > 0 && !section.title?.trim()
      )
    ) {
      return "untitled_section_must_be_first";
    }
  }

  #showMoveError(message) {
    this.toasts.error({
      key: "doc-index-section-move",
      data: {
        message: i18n(
          `documentation.category_settings.sidebar_structure_editor.${message}`,
          {
            count: MAX_SECTION_DEPTH,
          }
        ),
      },
    });
  }

  #moveItems(items, destination, target, before) {
    const targetItems = destination?.items ?? this.sections;
    const selected = new Set(items);
    const proposed = targetItems.filter((item) => !selected.has(item));
    if (target && !proposed.includes(target)) {
      return false;
    }
    const position = target
      ? proposed.indexOf(target) + (before ? 0 : 1)
      : proposed.length;
    proposed.splice(position, 0, ...items);
    if (!this.#canPlaceItems(items, destination, proposed)) {
      return false;
    }

    for (const item of items) {
      const source = isIndexSection(item)
        ? this.#siblings(item)
        : this.allSections.find((section) => section.items.includes(item))
            ?.items;
      if (source && source !== targetItems) {
        this.#removeItem(source, item);
      }
    }
    targetItems.splice(0, targetItems.length, ...proposed);
    this.#expandDestination(destination);
    this._saveToTransientData();
    return true;
  }

  #sectionLabel(section) {
    return (
      section.title?.trim() ||
      i18n(
        "documentation.category_settings.sidebar_structure_editor.first_section_no_title"
      )
    );
  }

  #initSections() {
    const saved = this.args.transientData?._docIndexEditorState;
    return saved?.length
      ? this.#readSections(saved, true)
      : this.#initSectionsFromModel();
  }

  #initSectionsFromModel() {
    return this.#readSections(this.args.indexData ?? []);
  }

  #readSections(sections, draft = false) {
    return sections.map((section) => this.#readSection(section, draft));
  }

  #readSection(section, draft) {
    const title = draft ? section.title : section.text;
    const items = section.items ?? section.links ?? [];
    return trackedObject({
      id: section.id ?? null,
      title,
      hiddenLinkCount:
        this.args.category?.doc_index_hidden_link_counts?.[section.id] ?? 0,
      items: trackedArray(
        items.map((item) => {
          if (item.type === "section") {
            return this.#readSection(item, draft);
          }
          if (draft) {
            return trackedObject({
              ...item,
              isEditing: !item.title && !item.href,
            });
          }
          return trackedObject({
            title: item.text,
            href: item.href,
            type: item.topic_id ? "topic" : "manual",
            topic_id: item.topic_id ?? null,
            topicTitle: item.topic_title,
            autoTitle: item.topic_id && !item.custom_title,
          });
        })
      ),
    });
  }

  #serializeSections() {
    const serialize = (section) => ({
      id: section.id,
      title: section.title,

      items: section.items.map((item) =>
        isIndexSection(item)
          ? { ...serialize(item), type: "section" }
          : {
              title: item.title,
              href: item.href,
              type: item.type,
              topic_id: item.topic_id,
              topicTitle: item.topicTitle,
              autoTitle: item.autoTitle,
            }
      ),
    });
    return this.sections.map(serialize);
  }

  #buildPayload() {
    const serialize = (section) => {
      const data = {
        id: section.id,
        title: section.title,
      };
      const serializeLink = (link) => ({
        title: link.autoTitle ? null : link.title,
        href: link.href,
        topic_id: link.topic_id,
      });
      if (section.items.some(isIndexSection)) {
        data.items = section.items.map((item) =>
          isIndexSection(item)
            ? { ...serialize(item), type: "section" }
            : { ...serializeLink(item), type: "link" }
        );
      } else {
        data.links = section.items.map(serializeLink);
      }
      return data;
    };
    return this.sections.map(serialize);
  }

  #refreshUnindexedCount(options) {
    this.#unindexedCounter.update(
      {
        references: draftTopicReferences(this.sections),
        checkSubcategories: !!this.args.category?.has_children,
      },
      options
    );
  }

  #showLinkLimit() {
    this.toasts.error({
      key: "doc-index-capacity",
      data: {
        message: i18n(
          "documentation.category_settings.sidebar_structure_editor.link_limit",
          {
            count: MAX_LINKS_PER_SECTION,
          }
        ),
      },
    });
  }

  #newSectionTitle() {
    return nextSectionTitle(this.allSections.map((section) => section.title));
  }

  #destinationValue(section) {
    return section.id ? String(section.id) : sectionUid(section);
  }

  #dismissAdditionToast() {
    if (this.#additionToast) {
      this.toasts.close(this.#additionToast);
      this.#additionToast = null;
    }
  }

  @bind
  _saveToTransientData() {
    this.args.captureRevision?.();
    const sections = this.#serializeSections();
    this._hasLocalChanges = true;
    this.args.form?.set("_docIndexEditorState", sections);
    const payload = this.#buildPayload();
    if (this.args.category?.isNew) {
      this.args.form.set("category_type_settings.doc_initial_index", payload);
    } else {
      this.args.form?.set(
        "doc_index_sections",
        JSON.stringify({ sections: payload })
      );
      this.args.form?.set("doc_index_topic_id", -1);
    }
    this.#refreshUnindexedCount();
  }

  <template>
    <div
      class={{dConcatClass
        "doc-category-index-editor"
        (if this.batchMode "--batch-mode")
      }}
      {{dDragAndDropAutoScroll target="window"}}
      {{compactDraggedSections}}
    >
      <DConditionalInElement @append={{true}} @element={{@toolbarElement}}>
        {{#unless this.batchMode}}
          <div class="doc-category-index-editor__toolbar-actions">
            <DButton
              class="btn-default doc-category-index-editor__toggle-all-sections"
              @action={{this.toggleAllSections}}
              @disabled={{not this.sections.length}}
              @icon={{this.toggleAllSectionsIcon}}
              @title={{this.toggleAllSectionsTitle}}
            />
            <DButton
              class="btn-default"
              @action={{this.toggleBatchMode}}
              @disabled={{not this.canToggleBatchMode}}
              @icon="list-check"
              @label="documentation.category_settings.sidebar_structure_editor.batch_edit"
            />
          </div>
        {{/unless}}
      </DConditionalInElement>

      {{#if this.batchMode}}
        <div class="doc-category-index-editor__batch-bar">
          <div class="doc-category-index-editor__batch-selection">
            {{#if this.canDragSelection}}
              <DDragHandle
                class="doc-category-index-editor__batch-drag-handle"
                @label={{i18n
                  "documentation.category_settings.sidebar_structure_editor.drag_selection"
                }}
                {{dDragAndDropSource
                  type=this.batchSourceType
                  canDrag=this.canDragBatch
                  onDragStart=this.batchDragStart
                  onDragEnd=this.batchDragEnd
                }}
              />
            {{/if}}
            <span class="doc-category-index-editor__batch-count">
              {{#if this.hasSelection}}
                {{this.selectionLabel}}
              {{else}}
                {{i18n
                  "documentation.category_settings.sidebar_structure_editor.batch_select_hint"
                }}
              {{/if}}
            </span>
            {{#if this.hasSelection}}
              <DButton
                class="btn-default btn-small"
                @action={{this.bulkDelete}}
                @icon="trash-can"
                @title="documentation.category_settings.sidebar_structure_editor.batch_delete"
              />
            {{/if}}
          </div>

          {{#if this.canDragSelection}}
            <DButton
              class="btn-default btn-small"
              @action={{this.moveSelection}}
              @label="documentation.move_selection.title"
            />
          {{/if}}
          <div class="doc-category-index-editor__batch-actions">
            <DButton
              class="btn-flat btn-small"
              @action={{this.selectAll}}
              @icon="check-double"
              @title="documentation.category_settings.sidebar_structure_editor.batch_select_all"
            />
            <DButton
              class="btn-flat btn-small"
              @action={{this.invertSelection}}
              @icon="right-left"
              @title="documentation.category_settings.sidebar_structure_editor.batch_invert"
            />
            <DButton
              class="btn-flat btn-small"
              @action={{this.clearSelection}}
              @icon="eraser"
              @title="documentation.category_settings.sidebar_structure_editor.batch_clear_selection"
            />
            <DButton
              class="btn-flat btn-small"
              @action={{this.toggleBatchMode}}
              @icon="xmark"
              @title="documentation.category_settings.sidebar_structure_editor.batch_close"
            />
          </div>
        </div>
      {{else if @categoryId}}
        <div
          class="doc-category-index-editor__missing-topics"
          inert={{not this.showUnindexedTopics}}
        >
          {{icon "circle-info"}}
          <span class="doc-category-index-editor__missing-topics-text">
            {{this.unindexedTopicsMessage}}
          </span>
          <div class="doc-category-index-editor__missing-topics-actions">
            <DButton
              class="btn-link doc-category-index-editor__review-topics"
              @action={{this.reviewUnindexedTopics}}
              @label={{if
                this.onlySubcategoryTopics
                "documentation.category_settings.sidebar_structure_editor.unindexed_topics.review_subcategories"
                "documentation.category_settings.sidebar_structure_editor.unindexed_topics.review"
              }}
            />
            {{#unless this.onlySubcategoryTopics}}
              <span
                aria-hidden="true"
                class="doc-category-index-editor__missing-topics-divider"
              ></span>
              <DButton
                class="btn-link"
                @action={{this.previewAllTopics}}
                @label="documentation.setup.add_all"
              />
            {{/unless}}
          </div>
        </div>
      {{/if}}

      <DReorderableListGroup
        @canMoveTo={{this.canMoveTo}}
        @destinationTree={{this.destinationTree}}
        @onMove={{this.applyItemMove}}
        as |group|
      >
        {{#let (editorGroup group this) as |reorderGroup|}}
          <DReorderableList
            class="doc-category-index-editor__sections"
            @controls="manual"
            @disabled={{this.batchMode}}
            @group={{reorderGroup}}
            @items={{this.sections}}
            @itemTag="div"
            @label={{this.sectionLabel}}
            @listId={{ROOT_LIST}}
            @listLabel={{this.topLevelLabel}}
            @onRemove={{this.removeSection}}
            @rowClass="doc-category-index-editor__section-row"
            @tag="div"
          >
            <:empty>
              <DEmptyState
                @body={{i18n
                  "documentation.category_settings.sidebar_structure_editor.empty"
                }}
              />
            </:empty>
            <:row as |section controls|>
              <SectionRow
                @categoryId={{@categoryId}}
                @controls={{controls}}
                @editor={{this}}
                @group={{reorderGroup}}
                @section={{section}}
              />
            </:row>
          </DReorderableList>
        {{/let}}
      </DReorderableListGroup>

      <DConditionalInElement
        @append={{true}}
        @element={{@footerElement}}
        @inline={{not @footerElement}}
      >
        {{#unless this.batchMode}}
          <div class="doc-category-index-editor__footer">
            <DButton
              class="btn-default btn-small"
              @action={{fn this.addSection null}}
              @disabled={{this.sectionLimitReached}}
              @icon="plus"
              @label="documentation.category_settings.sidebar_structure_editor.add_section"
            />
            {{#if this.sectionLimitReached}}
              <span class="doc-category-index-editor__capacity-message">
                {{this.sectionLimitMessage}}
              </span>
            {{/if}}
          </div>
        {{/unless}}
      </DConditionalInElement>
    </div>
  </template>
}
