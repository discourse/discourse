import { tracked } from "@glimmer/tracking";
import { assert } from "@ember/debug";
import { registerDestructor } from "@ember/destroyable";
import { action } from "@ember/object";
import { cancel, next as nextRunloop, schedule } from "@ember/runloop";
import type { DVirtualListApi } from "discourse/ui-kit/d-virtual-list";
import type { DRovingFocusApi } from "discourse/ui-kit/modifiers/d-roving-focus";
import LoadFeedbackTracker, {
  SkeletonRow,
} from "discourse/ui-kit/select/-internals/coordinators/load-feedback";
import SelectEngine, {
  type SelectOption,
  type SelectRow,
} from "discourse/ui-kit/select/select-engine";

// A row's estimated height before measurement (~2.4em option). Windowing refines it from
// the real DOM; a reasonable estimate only reduces the initial scroll jump.
const ROW_HEIGHT_ESTIMATE = 38;

/** An engine row with the DOM ids needed to render it. */
interface OptionRow extends SelectRow {
  /** Marks the row as an option rather than a placeholder. */
  isSkeleton: false;
  /**
   * Ties an option to its group's text boundaries for `aria-describedby`: a text header or
   * footer carries `boundaryId`, and each option in the group lists those ids, header first, in
   * `groupDescribedBy`, so a screen reader announces the group, which a flat listbox can't
   * convey by structure alone.
   */
  boundaryId?: string;
  /** The ids of the group's text header and footer, header first, for `aria-describedby`. */
  groupDescribedBy?: string;
}

/** A rendered list row: an engine row or a frontier skeleton. */
export type ListRow = OptionRow | SkeletonRow;

/** The rows of one rendered list, with the facts the list reads about them. */
export interface ListView {
  /** The rows, in list order. */
  rows: readonly ListRow[];
  /** The option set size the first option reports, or 0 without options. */
  setSize: number;
  /** How many listed options are selected. */
  selectedCount: number;
  /** How many rows the cursor can land on, disabled ones included. */
  navigableCount: number;
  /** How many leading rows are sticky. */
  stickyCount: number;
  /** The index of the last sticky row, which draws the seam; -1 without sticky rows. */
  lastStickyIndex: number;
}

interface WindowedListCoordinatorInit {
  /** The select's engine. */
  engine: SelectEngine;
  /** Decides when loading feedback shows. */
  feedback: LoadFeedbackTracker;
  /** The listbox's id. */
  getListboxId: () => string;
  /** Whether entering the list must move real focus into a modal. */
  isStaticModal: () => boolean;
  /** Called when the user picks while the query's results are still loading. */
  onStillLoading: () => void;
}

/**
 * Feeds the windowed listbox: its rows, the active option, the rows kept mounted, and jumps.
 * Keyboard activation clicks the active row, so keys and the pointer share one path.
 */
export default class WindowedListCoordinator {
  /**
   * The `key` of the currently roving-highlighted option, tracked so the `--active` class is
   * rendered from state by each option (see `SelectOptionContent`) instead of relying on the
   * modifier's imperative `classList` toggle — which the windowed list wipes when it
   * re-renders a row. The modifier still owns `aria-activedescendant` and navigation.
   */
  @tracked activeOptionKey: string | null = null;

  /**
   * The rows handed to the windowed list: the engine's rows, plus frontier skeleton
   * placeholders appended while a server source is fetching MORE rows at the tail (a reveal),
   * so the pending page reads as "more coming" in the list. Gated on `showRevealPlaceholder`,
   * which also carries the fast-source delay (no flash) and excludes a re-query (which
   * replaces the set rather than extending it). `buildListRows` runs on every render on
   * purpose: its output reflects live selection state as well as the displayed query.
   *
   * The facts are counted in the same pass. Structural rows and frontier skeletons carry no
   * option position, so they count neither towards the cursor nor the set. A non-empty list
   * also records the option to raw index map, so a logical jump target translates back to the
   * row's raw array index for the virtualizer scroll.
   *
   * @param options - The displayed source rows.
   * @param filter - The query that produced those rows.
   */
  buildListRows = (
    options: SelectOption[] | undefined,
    filter: string | undefined
  ): ListView => {
    // The list source always resolves to an object carrying `options`; the async
    // content wrapper's yield type just can't express that.
    assert("The list content resolves before its rows are built", options);
    assert(
      "The list content carries its displayed filter",
      filter !== undefined
    );

    const listboxId = this.#getListboxId();
    const rows: OptionRow[] = this.#engine
      .buildRows(this.#engine.listInputs(options, filter), filter)
      .map((row) => {
        const { groupOrdinal, groupText } = row;
        if (groupOrdinal == null || !groupText) {
          return { ...row, isSkeleton: false };
        }
        const headerId = `${listboxId}-group-${groupOrdinal}`;
        const footerId = `${headerId}-footer`;
        if (row.flags.textBoundary) {
          return {
            ...row,
            isSkeleton: false,
            boundaryId: row.flags.groupFooter ? footerId : headerId,
          };
        }
        const ids = [
          groupText.header && headerId,
          groupText.footer && footerId,
        ].filter(Boolean);
        return {
          ...row,
          isSkeleton: false,
          groupDescribedBy: ids.length ? ids.join(" ") : undefined,
        };
      });
    // Placeholders go below rows only: with every row hidden, the loading list shows instead.
    const all: readonly ListRow[] =
      this.#feedback.showRevealPlaceholder && rows.length
        ? [...rows, ...this.#feedback.frontierSkeletons]
        : rows;
    const view = {
      rows: all,
      setSize: 0,
      selectedCount: 0,
      navigableCount: 0,
      stickyCount: all.length,
      lastStickyIndex: -1,
    };
    const optionRawIndices: number[] = [];
    let sized = false;
    all.forEach((row, index) => {
      const option = this.optionRow(row);
      if (!option?.flags.sticky && view.stickyCount === all.length) {
        view.stickyCount = index;
      }
      if (option?.logicalIndex != null) {
        optionRawIndices.push(index);
      }
      if (!option || option.flags.textBoundary || option.flags.divider) {
        return;
      }
      if (!sized) {
        sized = true;
        view.setSize = option.setSize ?? 0;
      }
      if (option.flags.selected) {
        view.selectedCount++;
      }
    });
    view.navigableCount = optionRawIndices.length;
    view.lastStickyIndex = view.stickyCount - 1;
    if (all.length) {
      this.#optionRawIndices = optionRawIndices;
      this.#logicalNavCount = optionRawIndices.length;
    }
    return view;
  };

  /** Estimated row height for the windowing engine before a row is measured. */
  estimateRowSize = (): number => ROW_HEIGHT_ESTIMATE;

  /**
   * The row as an option row, or `undefined` for a placeholder.
   *
   * @param row - A rendered row.
   */
  optionRow = (row: ListRow): OptionRow | undefined =>
    row.isSkeleton === true ? undefined : row;

  /**
   * The raw row index the list should open on, so a windowed list reveals what is already
   * chosen instead of opening at row one. The roving cursor cannot do this alone: it seeds
   * from the mounted rows, and a selection below the fold is not among them.
   *
   * Deliberately weaker than the presenter's `shouldActivateSelected`, which governs where Enter
   * lands and so excludes `multiple`. Scrolling changes nothing about what Enter does, and a
   * multi-select's held rows are worth revealing too.
   */
  revealRowIndex = (rows: readonly ListRow[]): number | undefined => {
    if (!this.#engine.hasValue || this.#engine.filter !== "") {
      return undefined;
    }
    const index = rows.findIndex((row) => this.optionRow(row)?.flags.selected);
    return index === -1 ? undefined : index;
  };

  /**
   * Keeps the cursor's row mounted (or the held selection before a cursor exists), plus the text
   * boundaries of every mounted group. Without it the roving seed never sees a selection below
   * the fold, and Enter replaces the held value with row zero. Use `??`, not `||`: index 0 is
   * valid.
   */
  mountedRows = (rows: readonly ListRow[]) => {
    const kept = this.#keptIndex(rows) ?? this.revealRowIndex(rows);
    const boundaryIndices = this.#boundaryIndices(rows);

    return (indices: readonly number[]) => {
      const extras: Array<number | undefined> = kept == null ? [] : [kept];
      const collectBoundaries = (index: number) => {
        const row = rows[index];
        const option = row && this.optionRow(row);
        if (!option || option.groupOrdinal == null) {
          return;
        }
        extras.push(...(boundaryIndices.get(option.groupOrdinal) ?? []));
      };

      indices.forEach(collectBoundaries);
      if (kept != null) {
        collectBoundaries(kept);
      }
      return extras.filter((index): index is number => index != null);
    };
  };

  #engine: SelectEngine;
  #feedback: LoadFeedbackTracker;
  #getListboxId: () => string;
  #isStaticModal: () => boolean;
  #onStillLoading: () => void;
  #listboxApi: DVirtualListApi | null = null;
  #listboxRoving: DRovingFocusApi | null = null;

  /** Letters typed before the list mounted, typed into its roving once it has. */
  #heldKeys: string[] = [];
  #jumpTimer?: ReturnType<typeof nextRunloop>;
  #lastRows?: readonly ListRow[];
  #lastBoundaryIndices = new Map<number, number[]>();

  /**
   * Maps a logical option ordinal to its raw index in the rendered row array, so a jump target
   * (logical) can be scrolled through the virtualizer (which addresses rows by raw index).
   */
  #optionRawIndices: number[] = [];

  /**
   * The navigable option count, written by `buildListRows` as the list renders and read by
   * the jump handler to clamp a target. Kept off the template so a jump never clamps against a
   * stale window.
   */
  #logicalNavCount = 0;

  /**
   * The cursor row's key, so the row stays mounted where it now sits when rows shift ahead of
   * it. Kept even for a pointer press, which shows no highlight but still moves the cursor.
   */
  #activeMountedKey: string | null = null;

  /**
   * The cursor row's index in `rows` (its `data-index`), which the window keeps mounted. With
   * group headers it differs from the option's logical index.
   */
  #activeMountedIndex = tracked<number | undefined>(undefined);

  /** @param init - The engine, the loading feedback, and the list facts the coordinator reads. */
  constructor({
    engine,
    feedback,
    getListboxId,
    isStaticModal,
    onStillLoading,
  }: WindowedListCoordinatorInit) {
    this.#engine = engine;
    this.#feedback = feedback;
    this.#getListboxId = getListboxId;
    this.#isStaticModal = isStaticModal;
    this.#onStillLoading = onStillLoading;
    registerDestructor(this, () => cancel(this.#jumpTimer));
  }

  /**
   * `dRovingFocus` hands `onActivate` the active option element; clicking it runs the
   * same handler as a pointer click, so keyboard and pointer share one selection path.
   * The key stops here: page and modal shortcuts listen for Enter and ignore `preventDefault`.
   */
  @action
  activateElement(element: HTMLElement, event?: Event): void {
    event?.stopPropagation();
    if (this.#engine.awaitingQueryResults) {
      this.#onStillLoading();
      return;
    }
    element.click();
  }

  /**
   * Static in the mobile modal: moves DOM focus onto the list's tab stop (the selected option,
   * or the first), since the list lives in an `aria-modal` dialog the out-of-modal trigger can't
   * control. Each option offers this as it mounts, because a windowed list mounts its rows only
   * once its viewport has a size, after the list itself. Only an offer made while focus is still
   * outside the modal acts, so it happens once per open. A no-op for every other variant and
   * surface, which keep focus on their controller.
   */
  @action
  focusModalEntry(option: HTMLElement): void {
    if (!this.#isStaticModal()) {
      return;
    }
    schedule("afterRender", () => {
      const roving = this.#listboxRoving;
      const modal = option.closest("[aria-modal='true']");
      if (!roving || !modal || modal.contains(document.activeElement)) {
        return;
      }
      // Rows that mount after the roving seed carry no tab stop yet, so fall back to the
      // selected option, then the first. Moving the cursor stamps the tab stop, focuses it and
      // reports it through `trackActiveOption`, which keeps the row mounted.
      const items = roving.items();
      const target =
        roving.currentItem() ??
        items.find((item) => item.getAttribute("aria-selected") === "true") ??
        items[0];
      if (target) {
        roving.focusElement(target);
      }
    });
  }

  /** Hands focus from an emptied static-modal strip to the first list option. */
  @action
  focusFirstOption(): boolean {
    const focused = this.#listboxRoving?.focusFirst() ?? false;
    this.handleJump(0, "backward");
    return focused;
  }

  /** Moves the cursor to a logical option index, translated to the row's raw index. */
  @action
  handleJump(target: number, direction: "forward" | "backward"): void {
    cancel(this.#jumpTimer);
    if (this.#logicalNavCount === 0) {
      return;
    }

    target = this.#clampJumpTarget(target);
    if (target === 0 && direction === "backward") {
      this.resetListScroll();
    } else {
      this.#scrollToJumpTarget(target, direction);
    }
    this.#jumpTimer = nextRunloop(() =>
      this.#reconcileJump(target, direction, 0)
    );
  }

  /**
   * Records the windowed list's controller.
   *
   * @param api - The controller.
   */
  @action
  registerListboxApi(api: DVirtualListApi): void {
    this.#listboxApi = api;
  }

  /**
   * Re-arms the end edge when another page can load: after a settled page, including one that
   * added no rows, and after a raised `@maxLoaded`.
   */
  @action
  rearmEndAfterPage(): void {
    if (this.#engine.canRevealMore) {
      this.#listboxApi?.armEdge("end");
    }
  }

  /**
   * Re-measures the list against the overlay's applied size.
   *
   * The engine measures its scroll element as it mounts, which happens while the overlay is
   * still unpositioned and therefore has no height — so the first window computes empty. The
   * correcting measurement would otherwise arrive only when a resize is observed, on the
   * browser's schedule, leaving the list blank until then.
   */
  @action
  remeasureListbox(): void {
    this.#listboxApi?.remeasureViewport();
  }

  /** Receives the list's roving API and replays the type-ahead keys held until it mounted. */
  @action
  registerListboxRoving(api: DRovingFocusApi | null): void {
    this.#listboxRoving = api;
    const held = this.#heldKeys;
    this.#heldKeys = [];
    held.forEach((key) => api?.typeAhead(key));
  }

  /** Holds a letter for the list's type-ahead until the list mounts; false once it has. */
  holdTypeAhead(key: string): boolean {
    if (this.#listboxRoving) {
      return false;
    }
    this.#heldKeys.push(key);
    return true;
  }

  /** Drops held letters when the list closes, so they never reach a later opening. */
  forgetTypeAhead(): void {
    this.#heldKeys = [];
  }

  /**
   * Reads the active option again.
   *
   * @returns Whether there was one to read.
   */
  reannounceActive(): boolean {
    return this.#listboxRoving?.reannounceActive() ?? false;
  }

  /**
   * Drops the roving highlight key when the list unmounts, so a reopened list does not render a
   * stale `--active`. The list also unmounts mid-session when a slow re-query swaps in the
   * skeleton, which is exactly when the old highlight must not survive.
   */
  @action
  releaseListbox(): void {
    cancel(this.#jumpTimer);
    this.activeOptionKey = null;
    this.#activeMountedKey = null;
    this.#activeMountedIndex.value = undefined;
    this.#listboxApi = null;
    this.#listboxRoving = null;
    this.#heldKeys = [];
    this.#jumpTimer = undefined;
    this.#engine.listHidden();
  }

  /** Cancels cursor work without releasing a list that remains mounted. */
  @action
  clearCursor(): void {
    cancel(this.#jumpTimer);
    this.#jumpTimer = undefined;
    this.#listboxRoving?.clear();
    this.activeOptionKey = null;
    this.#activeMountedKey = null;
    this.#activeMountedIndex.value = undefined;
  }

  /** Scrolls the list back to the top. */
  @action
  resetListScroll(): void {
    cancel(this.#jumpTimer);
    this.#listboxApi?.scrollToOffset(0, { behavior: "auto" });
  }

  /**
   * Records the active option's `data-option-key` so each row renders its own `--active`,
   * disabled rows included. `null` clears it.
   */
  @action
  trackActiveOption(
    element: HTMLElement | null,
    meta?: { pointer: boolean }
  ): void {
    // A pointer press moves the cursor but does not SHOW it, the same distinction `:focus-visible`
    // draws: someone working with the mouse is looking at what they clicked, and a highlight
    // appearing on that row reads as a second kind of selection. The cursor still moves, so the
    // first arrow key continues from the row they acted on rather than jumping back to the top.
    this.activeOptionKey = meta?.pointer
      ? null
      : (element?.dataset.optionKey ?? null);
    this.#activeMountedKey = element?.dataset.optionKey ?? null;
    this.#activeMountedIndex.value =
      element?.dataset.index == null
        ? undefined
        : Number(element.dataset.index);
  }

  #clampJumpTarget(target: number): number {
    return Math.max(0, Math.min(target, this.#logicalNavCount - 1));
  }

  /** The cursor row's index in `rows`, found by key first, then by its last known index. */
  #keptIndex(rows: readonly ListRow[]): number | undefined {
    // Read first so the window extension re-runs on every cursor move: the key is written with
    // the index but is not tracked itself.
    const lastIndex = this.#activeMountedIndex.value;
    const key = this.#activeMountedKey;
    if (key != null) {
      const index = rows.findIndex((row) => this.optionRow(row)?.key === key);
      if (index !== -1) {
        return index;
      }
    }
    return lastIndex;
  }

  #reconcileJump(
    target: number,
    direction: "forward" | "backward",
    attempt: number
  ): void {
    if (this.#listboxRoving?.focusLogicalIndex(target)) {
      this.#jumpTimer = undefined;
      return;
    }

    if (attempt < 1 && this.#logicalNavCount > 0) {
      target = this.#clampJumpTarget(target);
      this.#scrollToJumpTarget(target, direction);
      this.#jumpTimer = nextRunloop(() =>
        this.#reconcileJump(target, direction, attempt + 1)
      );
      return;
    }

    this.#jumpTimer = undefined;
    if (direction === "forward") {
      this.#listboxRoving?.focusLast();
    } else {
      this.#listboxRoving?.focusFirst();
    }
  }

  #scrollToJumpTarget(target: number, direction: "forward" | "backward"): void {
    // `target` is a logical option ordinal; the virtualizer scrolls by raw row index, which
    // diverges once headers/dividers are interleaved. Translate before scrolling.
    const rawIndex = this.#optionRawIndices[target] ?? target;
    this.#listboxApi?.scrollToIndex(rawIndex, {
      align: direction === "forward" ? "end" : "start",
      behavior: "auto",
    });
  }

  /** The indices of each group's text boundaries, which its options' descriptions point at. */
  #boundaryIndices(rows: readonly ListRow[]): Map<number, number[]> {
    if (rows !== this.#lastRows) {
      const boundaryIndices = new Map<number, number[]>();
      rows.forEach((row, index) => {
        const option = this.optionRow(row);
        if (option?.flags.textBoundary && option.groupOrdinal != null) {
          const indices = boundaryIndices.get(option.groupOrdinal) ?? [];
          indices.push(index);
          boundaryIndices.set(option.groupOrdinal, indices);
        }
      });
      this.#lastRows = rows;
      this.#lastBoundaryIndices = boundaryIndices;
    }
    return this.#lastBoundaryIndices;
  }
}
