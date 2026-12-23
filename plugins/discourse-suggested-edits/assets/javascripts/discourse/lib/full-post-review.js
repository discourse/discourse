import { cached, tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { i18n } from "discourse-i18n";
import confirmSafely from "./confirm-safely.js";

const SHORTCUTS = {
  j: (review) => review.step(1),
  k: (review) => review.step(-1),
  a: (review) => review.accept(),
  r: (review) => review.reject(),
  e: (review) => review.startEdit(),
  z: (review) => review.undo(),
};

function t(key, options) {
  return i18n(`discourse_suggested_edits.review.full_post.${key}`, options);
}

/**
 * The state of the "Full post" view mode, shared by the post, its overview and
 * the bar that acts on the selected item. An item is one or more changes that
 * can only be shown together.
 */
export default class FullPostReview {
  /** The direction the selected item was scrolled out of view, if it was. */
  @tracked away = null;

  /** Where the items are, measured by the view. */
  @tracked layout = null;

  // The texts being edited by change id, or null outside of the editor.
  #drafts = tracked(null);
  // Undefined selects the first undecided item, null selects none.
  #selection = tracked(undefined);

  #a11y;
  #decisions;
  #dialog;
  #source;
  #view = null;

  /**
   * @param {object} options
   * @param {object} options.a11y
   * @param {import("./review-decisions").default} options.decisions
   * @param {object} options.dialog
   * @param {{ changes: object[], previewItems: object[], contextGaps: object[] | null, decisionsDisabled: boolean, canReword: boolean }} options.source -
   *   Read again on every use, so it can hold getters.
   */
  constructor({ a11y, decisions, dialog, source }) {
    this.#a11y = a11y;
    this.#decisions = decisions;
    this.#dialog = dialog;
    this.#source = source;
  }

  @cached
  get items() {
    const changes = new Map(
      this.#source.changes.map((change) => [change.id, change])
    );
    return this.#source.previewItems.map(
      ({ changeIds, kind, excerpt }, index) => ({
        index,
        number: index + 1,
        label: excerpt ? t(`${kind}_excerpt`, { excerpt }) : t(kind),
        changes: changeIds.map((id) => changes.get(id)),
      })
    );
  }

  /** The items with everything that depends on decisions and the selection. */
  @cached
  get itemStates() {
    return this.items.map((item) => {
      const status = this.#decisions.statusOf(item.changes);
      const isEdited =
        status === "accepted" && this.#decisions.isEdited(item.changes);
      const isSelected = item.index === this.selectedIndex;
      const statusLabel = status && t(`status.${isEdited ? "edited" : status}`);

      return {
        ...item,
        status,
        statusLabel,
        isSelected,
        name: t("item_name", {
          number: item.number,
          total: this.items.length,
          label: item.label,
          status: statusLabel ?? t("status.undecided"),
        }),
        variant: this.#variant({ status, isEdited, isSelected }),
      };
    });
  }

  get counts() {
    return this.#decisions.count(this.items.map(({ changes }) => changes));
  }

  get selectedIndex() {
    if (this.#selection.value === undefined) {
      return this.#undecidedIndexAfter(-1);
    }
    return this.#selection.value;
  }

  get selectedItem() {
    return this.itemStates[this.selectedIndex];
  }

  get isComplete() {
    return this.counts.remaining === 0;
  }

  get isEditing() {
    return this.#drafts.value !== null;
  }

  get drafts() {
    return this.selectedItem.changes.map((change) => ({
      change,
      text: this.#drafts.value.get(change.id),
    }));
  }

  get editedTexts() {
    return this.#decisions.editedTexts;
  }

  get canEdit() {
    return !this.#source.decisionsDisabled && this.#source.canReword;
  }

  /** What the latest decision did, for as long as it can be undone. */
  get lastStepMessage() {
    const step = this.#decisions.lastStep;
    if (!step) {
      return null;
    }

    return step.backTo
      ? `${this.#describeStep(step)} ${t("back_to_change", { number: step.backTo })}`
      : this.#describeStep(step);
  }

  get #isDirty() {
    return (
      this.isEditing &&
      this.drafts.some(({ change, text }) => text !== this.#textOf(change))
    );
  }

  /** The post's Markdown between a change and the next one. */
  markdownAfter(change) {
    // Only gaps keep the indentation of the first line.
    const gap = this.#source.contextGaps?.find(
      ({ after_change_id }) => after_change_id === change.id
    );
    return gap?.raw ?? change.context_after;
  }

  /**
   * @param {{ reveal: () => void, awayDirection: () => string | null }} view
   * @returns {() => void} Unregisters it.
   */
  registerView(view) {
    this.#view = view;
    return () => {
      this.#view = null;
      this.away = null;
    };
  }

  /** Selects the first undecided item again and drops the editor's text. */
  reset() {
    this.#selection.value = undefined;
    this.#drafts.value = null;
  }

  @action
  reveal() {
    this.#view?.reveal();
  }

  /** Selects an item, asking first if that would lose edited text. */
  @action
  async select(index, { reveal = true } = {}) {
    if (
      (this.isEditing && index === this.selectedIndex) ||
      !(await this.#leaveEditor())
    ) {
      return;
    }

    this.#selection.value = index;
    this.#a11y.announce(this.selectedItem.name);
    if (reveal) {
      this.reveal();
    }
  }

  @action
  step(offset) {
    const { length } = this.items;
    const from = this.selectedIndex ?? (offset > 0 ? -1 : length);
    return this.select((from + offset + length) % length);
  }

  @action
  selectNextUndecided() {
    const next = this.#undecidedIndexAfter(this.selectedIndex ?? -1);
    this.select(next ?? this.selectedIndex);
  }

  /** Shows something that is still undecided, preferably what is selected. */
  returnToUndecided() {
    if (this.selectedItem?.status === null) {
      this.reveal();
    } else {
      this.selectNextUndecided();
    }
  }

  @action
  finish() {
    this.#selection.value = null;
  }

  @action
  accept() {
    this.#decideInView("accepted");
  }

  @action
  reject() {
    this.#decideInView("rejected");
  }

  acceptRemaining() {
    const undecided = this.items.filter(
      ({ changes }) => this.#decisions.statusOf(changes) === null
    );
    this.#decisions.record(
      {
        type: "all_accepted",
        count: undecided.length,
        selectedIndex: this.selectedIndex,
      },
      undecided
        .flatMap(({ changes }) => changes)
        .filter(({ id }) => !this.#decisions.statuses.has(id))
        .map((change) => ({ change, status: "accepted" }))
    );
    this.finish();
    this.#a11y.announce(this.lastStepMessage);
    this.#announceProgress();
  }

  @action
  undo() {
    if (this.#source.decisionsDisabled || this.isEditing) {
      return;
    }

    const step = this.#decisions.undo();
    if (!step) {
      return;
    }

    // Decisions made in other modes had no selection.
    this.#selection.value =
      step.selectedIndex ?? this.#itemOf(step.changeId)?.index;
    this.#a11y.announce(t("undone"));
    this.#announceProgress();
    this.reveal();
  }

  @action
  startEdit() {
    if (!this.selectedItem || !this.canEdit || this.isEditing) {
      return;
    }

    if (this.#view?.awayDirection()) {
      this.reveal();
      return;
    }

    this.#drafts.value = new Map(
      this.selectedItem.changes.map((change) => [
        change.id,
        this.#textOf(change),
      ])
    );
    this.reveal();
  }

  updateDraft(change, text) {
    this.#drafts.value = new Map(this.#drafts.value).set(change.id, text);
  }

  @action
  saveEdit() {
    if (!this.canEdit) {
      return;
    }

    const { drafts } = this;
    this.#drafts.value = null;
    this.#decide("accepted", drafts);
  }

  /** @returns {Promise<boolean>} Whether the editor was closed. */
  @action
  cancelEdit() {
    return this.#leaveEditor();
  }

  @action
  handleShortcut(event) {
    const key = event.key.toLowerCase();
    if (
      !Object.hasOwn(SHORTCUTS, key) ||
      event.altKey ||
      event.ctrlKey ||
      event.metaKey ||
      event.shiftKey ||
      event.target.closest("input, textarea, select, [contenteditable]")
    ) {
      return;
    }

    // Discourse has its own shortcuts on most of these keys.
    event.preventDefault();
    event.stopPropagation();
    if (!event.repeat && !this.isEditing) {
      SHORTCUTS[key](this);
    }
  }

  // Never decides something the reviewer can't see.
  #decideInView(status) {
    if (
      !this.selectedItem ||
      this.#source.decisionsDisabled ||
      this.isEditing
    ) {
      return;
    }

    if (this.#view?.awayDirection()) {
      this.reveal();
    } else {
      this.#decide(
        status,
        this.selectedItem.changes.map((change) => ({ change }))
      );
    }
  }

  #decide(status, decisions) {
    const {
      index,
      changes,
      number,
      status: previousStatus,
    } = this.selectedItem;
    const next = this.#undecidedIndexAfter(index);
    const step = {
      type: status,
      changeId: changes[0].id,
      selectedIndex: index,
      backTo: next !== null && next < index ? next + 1 : null,
    };

    const editsText = decisions.some(
      ({ change, text }) => text !== undefined && text !== this.#textOf(change)
    );
    if (status !== previousStatus || editsText) {
      this.#decisions.record(
        step,
        decisions.map((decision) => ({ ...decision, status }))
      );
    }

    this.#selection.value = next;
    this.#a11y.announce(t(`decided.${status}`, { number }));
    this.#announceProgress();
    this.reveal();
  }

  async #leaveEditor() {
    if (
      this.#isDirty &&
      !(await confirmSafely(this.#dialog, {
        message: t("leave_edit_confirm"),
        cancelLabel: t("keep_editing"),
        confirmLabel: t("discard_edit"),
      }))
    ) {
      return false;
    }

    this.#drafts.value = null;
    return true;
  }

  #variant({ status, isEdited, isSelected }) {
    if (isEdited) {
      return "edited";
    }
    if (isSelected || !status || status === "mixed") {
      return "diff";
    }
    return status === "accepted" ? "after" : "before";
  }

  #textOf(change) {
    return this.editedTexts.get(change.id) ?? change.after_text;
  }

  // Wraps around, but never back to `index` itself.
  #undecidedIndexAfter(index) {
    const { length } = this.items;
    for (let offset = 1; offset <= length; offset++) {
      const candidate = (index + offset) % length;
      if (
        candidate !== index &&
        this.#decisions.statusOf(this.items[candidate].changes) === null
      ) {
        return candidate;
      }
    }
    return null;
  }

  #itemOf(changeId) {
    return this.items.find(({ changes }) =>
      changes.some(({ id }) => id === changeId)
    );
  }

  #describeStep({ type, count, changeId }) {
    return type === "all_accepted"
      ? t("decided.all_accepted", { count })
      : t(`decided.${type}`, { number: this.#itemOf(changeId)?.number });
  }

  #announceProgress() {
    const { selectedItem, counts } = this;
    if (selectedItem) {
      this.#a11y.announce(
        t("now_on", {
          number: selectedItem.number,
          total: counts.total,
          label: selectedItem.label,
        })
      );
      this.#a11y.announce(
        i18n("discourse_suggested_edits.review.remaining", {
          count: counts.remaining,
        })
      );
    } else {
      this.#a11y.announce(t("complete"));
      this.#a11y.announce(t("complete_counts", counts));
    }
  }
}
