import { tracked } from "@glimmer/tracking";

/**
 * What the reviewer decided about each change, by change id. Every view mode
 * records its decisions here, so undoing never brings back stale ones.
 */
export default class ReviewDecisions {
  @tracked editedTexts = new Map();
  @tracked statuses = new Map();

  #history = tracked([]);

  /** The latest step that can be undone, as it was passed to `record`. */
  get lastStep() {
    return this.#history.value.at(-1)?.step;
  }

  /**
   * @param {object} step - What to say about these decisions, such as in `lastStep`.
   * @param {{ change: object, status: "accepted" | "rejected" | null, text?: string }[]} decisions
   */
  record(step, decisions) {
    this.#history.value = [
      ...this.#history.value,
      { step, editedTexts: this.editedTexts, statuses: this.statuses },
    ];

    const statuses = new Map(this.statuses);
    const editedTexts = new Map(this.editedTexts);
    for (const { change, status, text } of decisions) {
      if (status) {
        statuses.set(change.id, status);
      } else {
        statuses.delete(change.id);
      }

      if (text === change.after_text) {
        editedTexts.delete(change.id);
      } else if (text !== undefined) {
        editedTexts.set(change.id, text);
      }
    }
    this.statuses = statuses;
    this.editedTexts = editedTexts;
  }

  /** @returns {object | undefined} The step that was undone. */
  undo() {
    const previous = this.#history.value.at(-1);
    if (previous) {
      this.#history.value = this.#history.value.slice(0, -1);
      this.statuses = previous.statuses;
      this.editedTexts = previous.editedTexts;
    }
    return previous?.step;
  }

  reset() {
    this.#history.value = [];
    this.statuses = new Map();
    this.editedTexts = new Map();
  }

  /**
   * @param {object[]} changes - Changes that are reviewed as one.
   * @returns {"accepted" | "rejected" | "mixed" | null} Null while any is undecided.
   */
  statusOf(changes) {
    const statuses = new Set(changes.map(({ id }) => this.statuses.get(id)));
    if (statuses.has(undefined)) {
      return null;
    }
    return statuses.size === 1 ? [...statuses][0] : "mixed";
  }

  isEdited(changes) {
    return changes.some(({ id }) => this.editedTexts.has(id));
  }

  /**
   * Counts decisions the way they are presented. A partly accepted group still
   * changes the post, so it counts as accepted.
   *
   * @param {object[][]} groups - Lists of changes that are reviewed as one.
   */
  count(groups) {
    const statuses = groups.map((changes) => this.statusOf(changes));
    const rejected = statuses.filter((status) => status === "rejected").length;
    const remaining = statuses.filter((status) => status === null).length;
    return {
      total: groups.length,
      accepted: groups.length - rejected - remaining,
      rejected,
      remaining,
      // Includes groups that are only partly decided so far.
      applicable: groups.filter((changes) =>
        changes.some(({ id }) => this.statuses.get(id) === "accepted")
      ).length,
    };
  }
}
