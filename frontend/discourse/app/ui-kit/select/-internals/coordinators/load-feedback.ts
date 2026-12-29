import { tracked } from "@glimmer/tracking";
import { registerDestructor } from "@ember/destroyable";
import { action } from "@ember/object";
import { trackedSet } from "@ember/reactive/collections";
import { cancel } from "@ember/runloop";
import discourseLater from "discourse/lib/later";
import { engineKey } from "discourse/ui-kit/select/-internals/engine/row-keys";
import type SelectEngine from "discourse/ui-kit/select/select-engine";

/**
 * A wait shorter than this gets no feedback, so a quick source or update never flashes a
 * placeholder or an announcement; only a wait long enough to read as stuck is shown.
 */
export const LOADING_FEEDBACK_DELAY = 250;
/** Placeholder rows appended at the loading frontier while a server page is in flight. */
const FRONTIER_SKELETON_COUNT = 3;
/** Placeholders for a load with nothing on screen to size it. */
const FULL_SKELETON_COUNT = 10;
/** A reload's fewest placeholders, so an empty list doesn't go blank. */
const MIN_RELOAD_SKELETON_COUNT = 1;

/** A pending-fetch placeholder row mixed into the windowed list at the loading frontier. */
export interface SkeletonRow {
  /** The row's key, distinct from every option's. */
  key: string;
  /** Marks the row as a placeholder. */
  isSkeleton: true;
  /** The label of the row a static placeholder stands in for, kept invisible to hold its size. */
  label?: string;
}

interface LoadFeedbackTrackerInit {
  /** The select's engine. */
  engine: SelectEngine;
  /** The `@skeletonCount` argument, if given. */
  getSkeletonCountArg: () => number | undefined;
}

/**
 * Decides when loading feedback shows. A fast load shows no placeholder, and a reload's skeleton
 * is sized from the rows the list last rendered.
 */
export default class LoadFeedbackTracker {
  #engine: SelectEngine;
  #frontierSkeletons: readonly SkeletonRow[] = Array.from(
    { length: FRONTIER_SKELETON_COUNT },
    (_, i) => ({ key: engineKey(`skeleton:${i}`), isSkeleton: true })
  );
  #getSkeletonCountArg: () => number | undefined;
  #loadFeedbackTimer?: ReturnType<typeof discourseLater>;

  /** The load the panel last reported, and the panel that reported it. */
  #trackedLoad?: {
    panel: HTMLElement;
    pending: boolean;
    revealPending: boolean;
  };

  /** The loading lists on screen. A popover swapping into a modal briefly mounts two. */
  #loadingLists = trackedSet<HTMLElement>();

  /** Whether a server load has run long enough to deserve a visible placeholder. */
  #loadFeedbackDue = tracked(false);

  /**
   * Rows the list last rendered, sizing a reload's skeleton. `null` means no list has rendered
   * in this panel session. Written from a modifier, after render.
   */
  #lastRenderedRowCount = tracked<number | null>(null);

  /** @param init - The engine, and a reader for `@skeletonCount`. */
  constructor({ engine, getSkeletonCountArg }: LoadFeedbackTrackerInit) {
    this.#engine = engine;
    this.#getSkeletonCountArg = getSkeletonCountArg;
    registerDestructor(this, () => cancel(this.#loadFeedbackTimer));
  }

  /** The placeholder rows shown below the loaded options while the next page loads. */
  get frontierSkeletons(): readonly SkeletonRow[] {
    return this.#frontierSkeletons;
  }

  /**
   * Distinct-keyed placeholder rows for the loading skeleton. A loading caption takes one
   * placeholder's place, so the panel keeps its height, except on a first load whose count the
   * call site set with `@skeletonCount`.
   */
  get skeletonRows(): Array<{ key: number }> {
    const set = this.#getSkeletonCountArg();
    let count = this.#skeletonCount;
    if (
      this.#engine.config.loadingStatus &&
      (set === undefined || this.#mirrors)
    ) {
      count = Math.max(count - 1, 1);
    }
    return Array.from({ length: count }, (_, key) => ({ key }));
  }

  /**
   * Whether to append frontier skeleton placeholders for a pending reveal (a server page
   * fetched at the tail). Gated on the load-feedback delay so a fast source shows none, and
   * on `serverRevealPending` so a re-query — which replaces the set — does not.
   */
  get showRevealPlaceholder(): boolean {
    return this.#loadFeedbackDue.value && this.#engine.serverRevealPending;
  }

  /**
   * Whether skeleton rows stand in for the results: the loading list is on screen, as for a first
   * page or behind rows that are all hidden, or a re-query has run past the delay. Skeletons
   * appended below a page that is still correct do not count; results are on screen then.
   */
  get showingSkeleton(): boolean {
    return this.#replaceRowsWhileReloading || this.#loadingLists.size > 0;
  }

  /**
   * Whether the previous rows stay mounted during a load. They give way once feedback is due,
   * because a re-query's old rows are wrong and still pickable.
   */
  get retainRowsWhileReloading(): boolean {
    return !this.#replaceRowsWhileReloading;
  }

  /**
   * Whether the previous rows should give way to the loading skeleton: a re-query has been in
   * flight long enough, or rows from another source are being replaced. Excludes a reveal,
   * whose rows are still correct and stay put.
   */
  get #replaceRowsWhileReloading(): boolean {
    return (
      (this.#feedbackDue || this.#engine.replacingRows) &&
      this.#engine.serverPending &&
      !this.#engine.serverRevealPending
    );
  }

  /**
   * Whether the load has earned visible feedback: by waiting out the delay, or at once for an
   * immediate reload, which replaced the list's source.
   */
  get #feedbackDue(): boolean {
    return this.#loadFeedbackDue.value || this.#engine.immediateLoadFeedback;
  }

  /**
   * A first load shows `@skeletonCount` rows, or fills the viewport. A reload mirrors the outgoing
   * row count so the panel keeps its size, never fewer than one so an empty list doesn't go blank.
   */
  get #skeletonCount(): number {
    const lastCount = this.#lastRenderedRowCount.value;
    if (lastCount == null) {
      return this.#getSkeletonCountArg() ?? FULL_SKELETON_COUNT;
    }
    return Math.min(
      Math.max(lastCount, MIN_RELOAD_SKELETON_COUNT),
      FULL_SKELETON_COUNT
    );
  }

  /** Whether the skeleton mirrors a list it replaces. */
  get #mirrors(): boolean {
    return this.#lastRenderedRowCount.value != null;
  }

  /**
   * Lowers the placeholder when the load changes: it starts, settles, or turns between a search
   * and a reveal. The timer starts in {@link loadStarted}, when the request actually goes out.
   *
   * Tracked from the panel rather than the listbox because the flag decides whether the listbox
   * exists at all ({@link retainRowsWhileReloading}). Armed from the listbox, raising it would
   * unmount the element carrying the timer, whose teardown lowers the flag again and remounts
   * it — a strobe rather than a load state. The panel spans both.
   */
  @action
  trackLoadFeedback(
    element: HTMLElement,
    [pending, revealPending]: [boolean, boolean]
  ): void {
    const last = this.#trackedLoad;
    // A recompute that leaves the load as it was keeps the request's feedback.
    if (
      last?.panel === element &&
      last.pending === pending &&
      last.revealPending === revealPending
    ) {
      return;
    }
    this.#trackedLoad = { panel: element, pending, revealPending };
    this.#loadFeedbackDue.value = false;
    if (!pending) {
      cancel(this.#loadFeedbackTimer);
    }
  }

  /**
   * Starts the placeholder's delay when the list's request goes out, after any debounce, so a
   * source that answers quickly shows nothing at all. Aborting the request stops its delay.
   *
   * @param signal - The request's abort signal.
   */
  loadStarted(signal?: AbortSignal): void {
    cancel(this.#loadFeedbackTimer);
    const timer = discourseLater(
      this,
      () => (this.#loadFeedbackDue.value = true),
      LOADING_FEEDBACK_DELAY
    );
    this.#loadFeedbackTimer = timer;
    signal?.addEventListener(
      "abort",
      () => {
        if (this.#loadFeedbackTimer === timer) {
          cancel(timer);
        }
      },
      { once: true }
    );
  }

  /**
   * Cancels the load-feedback timer when the panel closes, so a torn-down instance cannot have
   * the flag flipped under it. A panel already replaced by a newer one, as when the menu moves
   * into a modal, leaves the newer panel's feedback alone.
   */
  @action
  releaseLoadFeedback(element: HTMLElement): void {
    if (this.#trackedLoad?.panel !== element) {
      return;
    }
    this.#trackedLoad = undefined;
    cancel(this.#loadFeedbackTimer);
    this.#loadFeedbackDue.value = false;
    // Reset here rather than in `releaseListbox`: the listbox also unmounts mid-session when a
    // reload swaps in the skeleton, which is precisely when the outgoing count is needed.
    this.#lastRenderedRowCount.value = null;
  }

  /** Notes that the loading list is on screen. Runs after render. */
  @action
  loadingListShown(element: HTMLElement): void {
    this.#loadingLists.add(element);
  }

  /** Notes that a loading list left the screen. */
  @action
  loadingListGone(element: HTMLElement): void {
    this.#loadingLists.delete(element);
  }

  /** Records how many rows the list shows, so a reload's skeleton matches. Runs after render. */
  @action
  recordRowCount(_element: HTMLElement, [count]: [number]): void {
    this.#lastRenderedRowCount.value = count;
  }
}
