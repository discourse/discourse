import { tracked } from "@glimmer/tracking";
import { registerDestructor } from "@ember/destroyable";
import { action } from "@ember/object";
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
  /**
   * The filter's debounce delay. A new query's placeholder waits this long on top of the usual
   * delay.
   */
  getFilterDebounceDelay: () => number;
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
  #getFilterDebounceDelay: () => number;
  #getSkeletonCountArg: () => number | undefined;
  #loadFeedbackTimer?: ReturnType<typeof discourseLater>;

  /** Whether a server load has run long enough to deserve a visible placeholder. */
  #loadFeedbackDue = tracked(false);

  /**
   * Rows the list last rendered, sizing a reload's skeleton. `null` means no list has rendered
   * in this panel session. Written from a modifier, after render.
   */
  #lastRenderedRowCount = tracked<number | null>(null);

  /** @param init - The engine, and readers for the debounce delay and `@skeletonCount`. */
  constructor({
    engine,
    getFilterDebounceDelay,
    getSkeletonCountArg,
  }: LoadFeedbackTrackerInit) {
    this.#engine = engine;
    this.#getFilterDebounceDelay = getFilterDebounceDelay;
    this.#getSkeletonCountArg = getSkeletonCountArg;
    registerDestructor(this, () => cancel(this.#loadFeedbackTimer));
  }

  /** The placeholder rows shown below the loaded options while the next page loads. */
  get frontierSkeletons(): readonly SkeletonRow[] {
    return this.#frontierSkeletons;
  }

  /**
   * Distinct-keyed placeholder rows for the loading skeleton (`@skeletonCount` overrides). A
   * loading caption takes one placeholder's place, so the panel keeps its height.
   */
  get skeletonRows(): Array<{ key: number }> {
    let count = this.#getSkeletonCountArg();
    if (count === undefined) {
      count = this.#skeletonCount;
      if (this.#engine.config.loadingStatus) {
        count = Math.max(count - 1, 1);
      }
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
   * Whether skeleton rows stand in for the results: a first load or a re-query has run past the
   * delay. Skeletons appended below a page that is still correct do not count; results are on
   * screen then.
   */
  get showingSkeleton(): boolean {
    return this.#replaceRowsWhileReloading || this.#showInitialPlaceholder;
  }

  /**
   * Whether the previous rows stay mounted during a load. They give way once feedback is due,
   * because a re-query's old rows are wrong and still pickable.
   */
  get retainRowsWhileReloading(): boolean {
    return !this.#replaceRowsWhileReloading;
  }

  /**
   * The wait before feedback shows. A re-query adds the filter debounce, which runs before its
   * request starts.
   */
  get _loadFeedbackDelay(): number {
    return this.#engine.serverQueryPending
      ? LOADING_FEEDBACK_DELAY + this.#getFilterDebounceDelay()
      : LOADING_FEEDBACK_DELAY;
  }

  /**
   * Whether the previous rows should give way to the loading skeleton: a re-query has been in
   * flight long enough, or a changed `@loadContext` made them invalid at once. Excludes a reveal,
   * whose rows are still correct and stay put.
   */
  get #replaceRowsWhileReloading(): boolean {
    return (
      (this.#feedbackDue || this.#engine.contextReloadPending) &&
      this.#engine.serverPending &&
      !this.#engine.serverRevealPending
    );
  }

  /** Whether the first page has waited long enough for in-flow placeholder rows. */
  get #showInitialPlaceholder(): boolean {
    return this.#feedbackDue && this.#engine.serverAwaitingFirstPage;
  }

  /**
   * Whether the load has earned visible feedback: by waiting out the delay, or at once for an
   * immediate reload, which replaced the list's source.
   */
  get #feedbackDue(): boolean {
    return this.#loadFeedbackDue.value || this.#engine.immediateLoadFeedback;
  }

  /**
   * A first load fills the viewport. A reload mirrors the outgoing row count so the panel keeps
   * its size, never fewer than one so an empty list doesn't go blank.
   */
  get #skeletonCount(): number {
    const lastCount = this.#lastRenderedRowCount.value;
    if (lastCount == null) {
      return FULL_SKELETON_COUNT;
    }
    return Math.min(
      Math.max(lastCount, MIN_RELOAD_SKELETON_COUNT),
      FULL_SKELETON_COUNT
    );
  }

  /**
   * Arms the placeholder only once a load has been pending past the threshold, so a source
   * that answers quickly shows nothing at all.
   *
   * Tracked from the panel rather than the listbox because the flag decides whether the listbox
   * exists at all ({@link retainRowsWhileReloading}). Armed from the listbox, raising it would
   * unmount the element carrying the timer, whose teardown lowers the flag again and remounts
   * it — a strobe rather than a load state. The panel spans both.
   *
   * The second positional is whether the load is a re-query. It re-arms the timer when typing
   * turns an in-flight reveal or reload into one, which earns the longer threshold.
   */
  @action
  trackLoadFeedback(
    _element: HTMLElement,
    [pending]: [boolean, boolean]
  ): void {
    cancel(this.#loadFeedbackTimer);
    this.#loadFeedbackDue.value = false;
    // The first load isn't `serverPending`, but its wait earns feedback the same way.
    const firstLoad =
      this.#engine.serverAwaitingFirstPage && !this.#engine.belowMinChars;
    if (!pending && !firstLoad) {
      return;
    }
    const debounce = this._loadFeedbackDelay - LOADING_FEEDBACK_DELAY;
    // Keep debounce and source feedback as separate phases so shortened timers still leave
    // a retention window after the request starts.
    if (debounce) {
      this.#loadFeedbackTimer = discourseLater(
        this,
        () => this.#scheduleFeedback(),
        debounce
      );
    } else {
      this.#scheduleFeedback();
    }
  }

  /**
   * Cancels the load-feedback timer when the panel closes, so a torn-down instance cannot have
   * the flag flipped under it.
   */
  @action
  releaseLoadFeedback(): void {
    cancel(this.#loadFeedbackTimer);
    this.#loadFeedbackDue.value = false;
    // Reset here rather than in `releaseListbox`: the listbox also unmounts mid-session when a
    // reload swaps in the skeleton, which is precisely when the outgoing count is needed.
    this.#lastRenderedRowCount.value = null;
  }

  /** Records how many rows the list shows, so a reload's skeleton matches. Runs after render. */
  @action
  recordRowCount(_element: HTMLElement, [count]: [number]): void {
    this.#lastRenderedRowCount.value = count;
  }

  #scheduleFeedback(): void {
    this.#loadFeedbackTimer = discourseLater(
      this,
      () => (this.#loadFeedbackDue.value = true),
      LOADING_FEEDBACK_DELAY
    );
  }
}
