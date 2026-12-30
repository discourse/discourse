import { isDestroying, registerDestructor } from "@ember/destroyable";
import { action } from "@ember/object";
import { cancel, next as nextRunloop } from "@ember/runloop";
import { makeArray } from "discourse/lib/helpers";
import discourseLater from "discourse/lib/later";
import type A11y from "discourse/services/a11y";
import { LOADING_FEEDBACK_DELAY } from "discourse/ui-kit/select/-internals/coordinators/load-feedback";
import type { SelectionOrigin } from "discourse/ui-kit/select/-internals/engine/selection-updates";
import SelectEngine, {
  type SelectId,
  type SelectRecord,
  type SelectValue,
} from "discourse/ui-kit/select/select-engine";

/**
 * How long a settled query waits before it is reported. It must outlast the screen reader's
 * typing echo, which cuts off anything spoken under it.
 */
const RESULT_REPORT_DELAY = 1400;

/** A count report as last spoken or deliberately swallowed. */
interface AnnouncedCount {
  /** The query the report was about. */
  query: string;
  /** The text spoken, or swallowed. */
  message: string;
  /** What makes two reports the same news; the message itself when absent. */
  key?: string;
}

interface PendingCount extends AnnouncedCount {
  /** The timer that speaks the report. */
  timer: ReturnType<typeof discourseLater>;
  /** Reads the message again when the report fires, for text drawn after it was scheduled. */
  readMessage?: () => string;
  /**
   * The active option's key when the report was scheduled. If the cursor moved since, the report is
   * dropped.
   */
  activeKey: string | null;
  /** The report spoken last when this one was scheduled. */
  previous: AnnouncedCount | null;
  /** Speaks whatever the cursor did, for a list whose selection speech displaces the row's. */
  overridesCursor: boolean;
}

interface ScheduleReportParams {
  /** Speaks the report even when it repeats the last one. */
  repeatable?: boolean;
  /** Reads the message again when the report fires. */
  readMessage?: () => string;
  /** What makes two reports the same news. The message itself when absent. */
  key?: string;
  /** Speaks the report whatever the cursor did. */
  overridesCursor?: boolean;
}

interface SelectAnnouncerInit {
  /** Whether list-state reports may speak at this moment. Selection reports remain ungated. */
  canReport?: () => boolean;
  /** The service that speaks announcements. */
  a11y: A11y;
  /** The select's engine. */
  engine: SelectEngine;
  /** The active option's key, or `null` with no cursor. */
  getActiveOptionKey: () => string | null;
  /**
   * Reads the active option again. Returns whether it did, so a new search's count isn't spoken
   * over it.
   */
  reannounceActive: () => boolean;
  /**
   * Whether entering the list already conveys the result count, so the next count report is
   * skipped.
   */
  getShouldSuppressEntryCount: () => boolean;
  /**
   * Whether the list shows selected options as rows, which a multi-select does unless told not to.
   */
  listsHeldRows?: () => boolean;
  /**
   * Whether a pending reveal has waited long enough to show its frontier placeholders. The
   * "loading more" report follows the same signal, so it is spoken in the render that draws them.
   */
  isRevealDue?: () => boolean;
  /** Whether a single-select pick is spoken, for a select with no trigger to read it back. */
  speaksSinglePick?: () => boolean;
}

interface ValueChangedParams {
  /** Where the change came from, when it wasn't a plain pick. */
  origin?: SelectionOrigin;
  /** `"clear"` when the selection was cleared. */
  reason?: "clear";
  /** Called when a value was added while a query was typed. */
  onAddedWithQuery: () => void;
}

/**
 * Decides what a screen reader hears about a select: changes to the value, result counts and slow
 * loads. When several reports compete, it picks the one to speak.
 */
export default class SelectAnnouncer {
  #a11y: A11y;
  #canReport: () => boolean;
  #suppressionTimers = new Set<ReturnType<typeof nextRunloop>>();
  #updateTimer?: ReturnType<typeof discourseLater>;
  #engine: SelectEngine;
  #getActiveOptionKey: () => string | null;
  #getShouldSuppressEntryCount: () => boolean;
  #isRevealDue: () => boolean;
  #listsHeldRows: () => boolean;
  #reannounceActive: () => boolean;
  #speaksSinglePick: () => boolean;

  /**
   * The last count spoken or swallowed. Reports dedupe on the message alone; the query only
   * tells a new search from more rows for the same one.
   */
  #lastAnnouncedCount: AnnouncedCount | null = null;

  /**
   * The query whose paged set already announced a known total. More pages for it can move that
   * figure as transformers hide or add rows, and each row's `aria-setsize` already carries the new
   * value, so a reveal stays quiet. A cursor source is the exception: it has no total until its
   * last page declares completeness, so that one reveal legitimately announces.
   */
  #knownTotalQuery: string | null = null;

  /** A count waiting to learn whether the cursor moved; see `announceCount`. */
  #pendingCount?: PendingCount;

  #suppressNextCount = false;

  /** Whether a "loading more" was announced and still owes its completion. */
  #revealAnnounced = false;

  /** The last limit message spoken, so an in-place update that repeats it stays silent. */
  #lastAnnouncedLimit: string | null = null;

  /** The last keep-typing "characters remaining" announced, so a repeat isn't re-read. */
  #lastAnnouncedRemaining: number | null = null;

  /** The hint waiting for typing, or what opening says, to settle. */
  #hintTimer?: ReturnType<typeof discourseLater>;

  /** Once per open session: it says the same each time the query is emptied. */
  #typeHintAnnounced = false;

  /**
   * Keyed on the query, not a flag: the hint unmounts and remounts as the window grows, and only
   * a new query should re-read it.
   */
  #narrowAnnouncedFor: string | null = null;

  /** @param init - The a11y service, the engine, and the list state the announcer reads. */
  constructor({
    a11y,
    canReport = () => true,
    engine,
    getActiveOptionKey,
    reannounceActive,
    getShouldSuppressEntryCount,
    isRevealDue = () => false,
    listsHeldRows = () => false,
    speaksSinglePick = () => false,
  }: SelectAnnouncerInit) {
    this.#a11y = a11y;
    this.#canReport = canReport;
    this.#engine = engine;
    this.#getActiveOptionKey = getActiveOptionKey;
    this.#reannounceActive = reannounceActive;
    this.#getShouldSuppressEntryCount = getShouldSuppressEntryCount;
    this.#isRevealDue = isRevealDue;
    this.#listsHeldRows = listsHeldRows;
    this.#speaksSinglePick = speaksSinglePick;
    registerDestructor(this, () => this.cancelPending());
  }

  /** Whether a pending reveal is due its report; the list re-runs {@link announceReveal} on it. */
  get revealDue(): boolean {
    return this.#isRevealDue();
  }

  /**
   * Politely announces the result count to screen readers via the shared `a11y`
   * service (never a per-component live region, never assertive), skipping repeats.
   *
   * Reports the set size, matching `aria-setsize`, so a transformer that hides or adds rows
   * changes both together. The source's total only chooses the wording: "results" when it is
   * known, "results loaded" while a cursor source is still paging.
   *
   * A list that shows its selected options as rows also says how many of the results are
   * selected, and for which query: "2 results for “bl”, 1 of them selected". Filtering takes
   * selected rows out of the listbox, and VoiceOver with Chrome reports that as the selection
   * itself changing ("selection deleted, 1 item selected"), in place of the row the cursor
   * moved to. This report says what the list is showing instead, so it is spoken whatever the
   * cursor did. `selectedCount` counts the selected rows among the loaded results, and `filter`
   * is the text those results answer.
   */
  @action
  announceCount(
    _element: HTMLElement,
    [setSize, total, query, selectedCount = 0, filter = ""]: [
      number,
      number | undefined,
      string?,
      number?,
      string?,
    ]
  ): void {
    if (!this.#canReport()) {
      return;
    }

    // Mid-load the rows on screen are the previous query's and the total is already cleared,
    // so any count now describes stale rows. Settling re-fires this with the real numbers.
    if (this.#engine.serverPending) {
      return;
    }

    const settledQuery = query ?? "";
    if (this.#engine.isAsync) {
      // A count still waiting to be said is redone, since the selection can change meanwhile.
      if (
        this.#knownTotalQuery === settledQuery &&
        this.#pendingCount?.query !== settledQuery
      ) {
        return;
      }
      this.#knownTotalQuery = total == null ? null : settledQuery;
    }
    const count =
      total == null
        ? this.#engine.text("resultsLoaded", { count: setSize })
        : this.#engine.text("resultsCount", { count: setSize });
    const listsHeldRows = this.#listsHeldRows();
    const report: AnnouncedCount = listsHeldRows
      ? {
          query: settledQuery,
          message: this.#filteredMessage(count, filter, selectedCount),
          key: `${count}\n${selectedCount}`,
        }
      : { query: settledQuery, message: count };

    if (this.#suppressNextCount) {
      this.#suppressNextCount = false;
      // Record the suppressed message as last-known, or a later run of the same query would be
      // treated as fresh news and announce what was deliberately swallowed.
      this.#lastAnnouncedCount = report;
      return;
    }

    // Whether this count is worth saying depends on something that has not happened yet: the
    // roving cursor re-seeds later in this same render, and a cursor that moves takes the voice
    // with it. So hold the message and decide once it has settled.
    this.#scheduleReport(settledQuery, report.message, {
      key: report.key,
      overridesCursor: listsHeldRows,
    });
  }

  /**
   * Opening is a fresh context, so the count always announces, unless opening seeds a cursor:
   * the row's own "1 of 15" says it, and readers drop one of two simultaneous reports. The count
   * is recorded, so a later change still announces.
   */
  @action
  announceCountOnEntry(
    element: HTMLElement,
    args: [number, number | undefined, string?, number?, string?]
  ): void {
    if (!this.#canReport()) {
      return;
    }

    this.#lastAnnouncedCount = null;
    this.#knownTotalQuery = null;

    if (this.#getShouldSuppressEntryCount()) {
      this.#suppressNextCount = true;
    }

    this.announceCount(element, args);
  }

  /**
   * Reports an empty result set through the count's dedupe slot and suppression flag. Held for
   * the count's delay: the list unmounts the moment a query matches nothing, and the reader
   * re-introduces the combobox, cutting off anything said at once.
   */
  @action
  announceNoResults(element: HTMLElement, [query]: [string?] = []): void {
    if (!this.#canReport()) {
      return;
    }

    // Speaks what the empty state shows: the noResults text, or a consumer block in its place,
    // read again when the report fires because a block can still be catching up with the query.
    // An empty text still replaces a held count below; it is just never spoken.
    const readMessage = () =>
      element.textContent?.replace(/\s+/g, " ").trim() ?? "";
    const message = readMessage();
    const settledQuery = query ?? "";

    if (this.#suppressNextCount) {
      this.#suppressNextCount = false;
      this.#cancelPendingCount();
      this.#lastAnnouncedCount = { query: settledQuery, message };
      return;
    }

    // Replaces any held count rather than queueing behind it: the rows that count described are
    // gone, and reporting them now would describe a list the reader can no longer reach.
    this.#scheduleReport(settledQuery, message, {
      repeatable: true,
      readMessage,
    });
  }

  /**
   * Politely reports a server reveal, which is otherwise silent until its frontier placeholders
   * appear. Runs again when the reveal settles or becomes due, and speaks only once it is due, so
   * a fast page says nothing.
   */
  @action
  announceReveal(): void {
    if (!this.#canReport()) {
      this.#revealAnnounced = false;
      return;
    }

    // A new query is also pending and also retains its rows, but it is not more results — its
    // own count announcement covers it when it lands.
    if (this.#engine.serverRevealPending) {
      if (this.#isRevealDue() && !this.#revealAnnounced) {
        this.#revealAnnounced = true;
        this.#say(this.#engine.text("loadingMore"));
      }
      return;
    }

    if (this.#revealAnnounced && !this.#engine.serverPending) {
      this.#revealAnnounced = false;
      this.#say(this.#engine.text("loadingComplete"));
    }
  }

  /** Speaks the loading caption, which a live region would miss on the render that mounts it. */
  @action
  announceLoading(): void {
    if (this.#canReport()) {
      this.#say(this.#engine.text("loadingLabel"));
    }
  }

  /**
   * Announces the keep-filtering hint once per query. The visible status node stays for
   * sighted users; a live region announces unreliably on the render that mounts it.
   */
  @action
  announceNarrow(): void {
    if (!this.#canReport()) {
      return;
    }

    const filter = this.#engine.filter;
    if (filter === this.#narrowAnnouncedFor) {
      return;
    }
    this.#narrowAnnouncedFor = filter;
    // Longer than the default window: the cap is typically reached while scrolling, when a
    // screen reader is still voicing option changes and would miss a short-lived message.
    this.#say(this.#engine.text("maxLoaded"), 5000);
  }

  /**
   * Politely announces the keep-typing hint as the query changes below `@minChars`, once typing
   * settles: like the result count, anything spoken while the reader is still typing is cut off
   * by the echo, and the next keystroke changes the count anyway. Reads the count current when it
   * fires, says nothing if the hint has gone by then, and is deduped on the remaining count.
   */
  @action
  announceMinChars(element: HTMLElement): void {
    this.#scheduleHint(element, () => {
      const remaining = this.#engine.remainingMinChars;
      if (remaining === this.#lastAnnouncedRemaining) {
        return;
      }
      this.#lastAnnouncedRemaining = remaining;
      this.#say(this.#engine.text("minChars", { count: remaining }));
    });
  }

  /**
   * Politely announces what typing is for, once per open session and after what opening itself
   * says. An empty list speaks the same text as its empty state instead.
   */
  @action
  announceTypeHint(element: HTMLElement): void {
    this.#scheduleHint(element, () => {
      if (!this.#typeHintAnnounced) {
        this.#typeHintAnnounced = true;
        this.#say(element.textContent?.trim() ?? "");
      }
    });
  }

  /**
   * A fresh entry into the below-threshold state (the hint mounting) always announces, even when
   * the remaining count matches what was last announced before the user briefly rose above the
   * threshold — otherwise re-entering the same partial query would stay silent. Updates while the
   * hint stays mounted keep deduping through {@link announceMinChars}.
   */
  @action
  announceMinCharsOnEntry(element: HTMLElement): void {
    if (!this.#canReport()) {
      return;
    }

    this.#lastAnnouncedRemaining = null;
    this.announceMinChars(element);
  }

  /**
   * Announces the limit hint through the shared `a11y` service — the visible node keeps
   * `role="status"` for sighted users, but a freshly-mounted live region announces unreliably,
   * so the message is spoken here instead. Deduped on the text while the hint stays mounted, so an
   * in-place message swap that repeats reads only once.
   */
  @action
  announceLimit(
    _element: HTMLElement,
    [message]: [string, ...dependencies: unknown[]]
  ): void {
    if (!this.#canReport()) {
      return;
    }

    if (message === this.#lastAnnouncedLimit) {
      return;
    }
    this.#lastAnnouncedLimit = message;
    this.#say(message);
  }

  /**
   * A fresh entry into a limit state (the hint mounting) always announces, even when the message
   * matches what was last announced before the hint briefly unmounted — otherwise re-reaching the
   * cap, or reopening a select that is still at the cap, would stay silent. Later in-place updates
   * keep deduping through {@link announceLimit}.
   */
  @action
  announceLimitOnEntry(element: HTMLElement, args: [string]): void {
    if (!this.#canReport()) {
      return;
    }

    this.#lastAnnouncedLimit = null;
    this.announceLimit(element, args);
  }

  /** Announces that keyboard activation is held until the replacement results arrive. */
  announceStillLoading(): void {
    if (!this.#canReport()) {
      return;
    }

    this.#say(this.#engine.text("stillLoading"));
  }

  /**
   * Drops the dedupe keys whose subject is the open session rather than a mounted node, so a
   * reopened panel is a fresh context.
   *
   * Deliberately NOT in `releaseListbox`. That runs whenever `<DVirtualList>` unmounts, which
   * also happens mid-session when a slow re-query swaps in the skeleton — resetting there would
   * re-read the narrow hint on every reload and throw away a reveal's owed completion. It is the
   * same distinction `releaseLoadFeedback` already draws for the outgoing row count.
   *
   * Unguarded by the open→closed transition, like the query reset on close: a spurious close
   * only fires when the panel is already shut, where clearing is inert.
   */
  releaseSession(): void {
    // A count still waiting on the cursor describes a list the reader has closed, and would be
    // read out over whatever they moved on to.
    this.#cancelPendingCount();
    // Keyed on the query, and closing resets the query to "" — so without this the next open
    // compares "" against "" and the hint stays silent for the rest of the component's life.
    this.#narrowAnnouncedFor = null;
    this.#typeHintAnnounced = false;
    // A "loading more" interrupted by a close otherwise leaves its debt standing, and the next
    // open's first pending→settled transition pays it as a completion nobody started.
    this.#revealAnnounced = false;
  }

  /** Invalidates reports about the previous list without ending the open session. */
  reloadList(): void {
    this.#cancelPendingCount();
    this.#knownTotalQuery = null;
    this.#lastAnnouncedCount = null;
    this.#suppressNextCount = false;
    this.#revealAnnounced = false;
  }

  /** Confirms programmatic intent even when the controlled value does not change. */
  reconfirm(record: SelectRecord, origin: SelectionOrigin): void {
    if (!this.#engine.multiple && (origin.programmatic || origin.record)) {
      this.#say(
        this.#engine.text("optionSelected", {
          item: this.#engine.getSelectionLabel(record),
        })
      );
    }
  }

  /** Speaks a batch that added nothing, so the skipped rows are not met with silence. */
  bulkUnchanged({ held, limit }: { held: number; limit: number }): void {
    this.#suppressCount();
    this.#say(
      limit === 0
        ? this.#engine.text("allAlreadySelected")
        : this.#bulkSummary(0, held, limit)
    );
  }

  /** Delays feedback so work that finishes quickly stays silent. */
  updateStarted(isCurrent: () => boolean): void {
    cancel(this.#updateTimer);
    this.#updateTimer = discourseLater(() => {
      this.#updateTimer = undefined;
      if (!isDestroying(this) && isCurrent()) {
        this.#say(this.#engine.text("updatingSelection"));
      }
    }, LOADING_FEEDBACK_DELAY);
  }

  /**
   * Says a message politely, for feedback a coordinator owns.
   *
   * @param message - The text to say.
   */
  say(message: string): void {
    this.#say(message);
  }

  /**
   * Announces a selection change. Runs before the parent applies the value, and may call
   * `onAddedWithQuery` when an add happened under a query.
   */
  valueChanged(
    oldValues: SelectValue,
    nextValues: SelectValue,
    { onAddedWithQuery, origin, reason }: ValueChangedParams
  ): void {
    if (origin?.bulk) {
      const { added, held, limit } = origin.bulk;
      this.#suppressCount();
      this.#say(this.#bulkSummary(added, held, limit));
      return;
    }
    if (reason === "clear" && this.#engine.hasValue) {
      const kept = makeArray(nextValues);
      if (kept.length === 0) {
        this.#say(this.#engine.text("selectionCleared"));
      } else {
        // Locked values survived the clear, so say what went rather than that it emptied.
        this.#sayRemoved(
          this.#engine.removedValues(makeArray(oldValues), kept)
        );
      }
      return;
    }
    if (this.#engine.multiple) {
      const { added, removed } = this.#engine.diffValues(
        makeArray(oldValues),
        makeArray(nextValues)
      );

      // Where rows show the selection, or a query is about to clear, the change re-runs the
      // count. The pick or removal announces itself, and a count landing after it would speak
      // over it. The next query reports the new selected count.
      const addedWithQuery = added !== undefined && this.#engine.filter !== "";
      if (
        addedWithQuery ||
        (this.#listsHeldRows() &&
          (added !== undefined || removed !== undefined))
      ) {
        this.#suppressCount();
      }

      if (added !== undefined) {
        this.#say(
          this.#engine.text("optionAdded", { item: this.#labelOf(added) })
        );
        if (addedWithQuery) {
          onAddedWithQuery();
        }
      } else if (removed !== undefined) {
        this.#sayRemoved([removed]);
      }
    } else if (nextValues == null && this.#engine.hasValue) {
      // Choosing a value is conveyed by the row's own selected state and by the trigger reading
      // back the new value. Clearing has neither: the row simply stops being selected and the
      // trigger's name changes, and a name change on an already-focused element is not reliably
      // re-read. So the one single-select transition that needs saying out loud is this one.
      this.#say(this.#engine.text("selectionCleared"));
    } else if (nextValues != null && this.#speaksSinglePick()) {
      this.#say(
        this.#engine.text("optionSelected", {
          item: this.#labelOf(nextValues),
        })
      );
    } else if (origin && nextValues != null) {
      const record = this.#engine.resolveSingleSync(nextValues);
      if (record) {
        this.reconfirm(record, origin);
      }
    }
  }

  /** Cancels every deferred report, including delayed selection-update feedback. */
  cancelPending(): void {
    this.#cancelPendingCount();
    this.#revealAnnounced = false;
    this.#cancelHint();
    cancel(this.#updateTimer);
    this.#updateTimer = undefined;
    for (const timer of this.#suppressionTimers) {
      cancel(timer);
    }
    this.#suppressionTimers.clear();
    this.#suppressNextCount = false;
  }

  /** Prevents a batch from being followed by a result-count report. */
  #suppressCount(): void {
    this.#cancelPendingCount();
    this.#suppressNextCount = true;
    this.#resetSuppressionNextRunloop();
  }

  /**
   * Composes a batch's parts, leaving out the empty ones. An empty summary text drops the whole
   * announcement, since its parts were never meant to be spoken alone.
   */
  #bulkSummary(added: number, held: number, limit: number): string {
    let message = this.#engine.text("optionsAdded", { count: added });
    for (const [key, count] of [
      ["optionsNotAddedHeld", held],
      ["optionsNotAddedLimit", limit],
    ] as const) {
      const part = count > 0 ? this.#engine.text(key, { count }) : "";
      if (!part) {
        continue;
      }
      if (!message) {
        message = part;
        continue;
      }
      message = this.#engine.text("bulkAddSummary", {
        added: message,
        not_added: part,
      });
      if (!message) {
        return "";
      }
    }
    return message;
  }

  /** Speaks politely; an empty text is "no text", and announcing it would clear the queue. */
  #say(message: string, duration?: number): void {
    if (!message.trim()) {
      return;
    }
    this.#a11y.announce(message, "polite", duration);
  }

  /** A held value's label, or the value itself when nothing resolves it. */
  #labelOf(value: SelectId): string {
    const record = this.#engine.resolveSingleSync(value);
    return record ? this.#engine.getSelectionLabel(record) : String(value);
  }

  /** Names a single removed value; counts several. */
  #sayRemoved(removed: readonly SelectId[]): void {
    if (removed.length > 1) {
      this.#say(this.#engine.text("optionsRemoved", { count: removed.length }));
      return;
    }
    const [value] = removed;
    if (value === undefined) {
      return;
    }
    this.#say(
      this.#engine.text("optionRemoved", { item: this.#labelOf(value) })
    );
  }

  #resetSuppressionNextRunloop(): void {
    const timer = nextRunloop(() => {
      this.#suppressionTimers.delete(timer);
      this.#suppressNextCount = false;
    });
    this.#suppressionTimers.add(timer);
  }

  #cancelHint(): void {
    cancel(this.#hintTimer);
    this.#hintTimer = undefined;
  }

  /** Reports a hint once things settle, unless it has gone by then. A newer hint replaces it. */
  #scheduleHint(element: HTMLElement, report: () => void): void {
    this.#cancelHint();
    if (!this.#canReport()) {
      return;
    }

    this.#hintTimer = discourseLater(() => {
      this.#hintTimer = undefined;
      if (element.isConnected && this.#canReport()) {
        report();
      }
    }, RESULT_REPORT_DELAY);
  }

  #cancelPendingCount(): void {
    if (this.#pendingCount) {
      cancel(this.#pendingCount.timer);
      this.#pendingCount = undefined;
    }
  }

  /**
   * The result count with the filter it answers and how many of those results are selected. An
   * emptied count silences the report as it does anywhere else, and an emptied selected part
   * leaves the plain count, since the sentence was never meant to be spoken without it.
   */
  #filteredMessage(
    count: string,
    filter: string,
    selectedCount: number
  ): string {
    const selected =
      selectedCount === 0
        ? this.#engine.text("noneOfResultsSelected")
        : this.#engine.text("selectedOfResults", { count: selectedCount });
    if (!count.trim() || !selected.trim()) {
      return count;
    }
    return filter === ""
      ? this.#engine.text("filteredResultsAll", { results: count, selected })
      : this.#engine.text("filteredResults", {
          results: count,
          query: filter,
          selected,
        });
  }

  /**
   * Speaks a held count unless the cursor moved (the row says "N of M"), or a new search left the
   * cursor in place (re-read the row instead). Held-row lists always speak it. A report already
   * handed to the a11y service can outlive its list; that is accepted, see the README.
   */
  #resolvePendingCount(): void {
    const pending = this.#pendingCount;
    this.#pendingCount = undefined;
    if (!pending || isDestroying(this) || !this.#canReport()) {
      return;
    }
    // A newer query is loading, so the rows the count describes are already stale.
    if (this.#engine.serverPending && !this.#engine.serverRevealPending) {
      return;
    }

    const message = pending.readMessage?.() ?? pending.message;
    this.#lastAnnouncedCount = {
      query: pending.query,
      message,
      key: pending.key,
    };

    if (pending.overridesCursor) {
      this.#say(message);
      return;
    }

    const activeOptionKey = this.#getActiveOptionKey();
    if (activeOptionKey != null && activeOptionKey !== pending.activeKey) {
      return;
    }

    // Only when the reader's question changed. More rows arriving for the *same* question already
    // have their own announcement, and re-reading the row would compete with it.
    const isNewSearch = pending.previous?.query !== pending.query;
    if (isNewSearch && activeOptionKey != null && this.#reannounceActive()) {
      return;
    }

    this.#say(message);
  }

  /**
   * Holds a report until the reader has stopped typing and the cursor has settled, capturing what
   * the decision in `#resolvePendingCount` will be made against.
   */
  #scheduleReport(
    query: string,
    message: string,
    {
      repeatable = false,
      readMessage,
      key,
      overridesCursor = false,
    }: ScheduleReportParams = {}
  ): void {
    // Only the same search reporting the same count again is old news. A new search answers even
    // when its count is unchanged, or a screen reader user can't tell that it ran.
    const last = this.#lastAnnouncedCount;
    if (
      !repeatable &&
      last &&
      last.query === query &&
      (last.key ?? last.message) === (key ?? message)
    ) {
      // A report still waiting for an earlier query describes rows that are gone, and would
      // otherwise be spoken after this query settled.
      if (this.#pendingCount?.query !== query) {
        this.#cancelPendingCount();
      }
      return;
    }

    this.#cancelPendingCount();
    this.#pendingCount = {
      query,
      message,
      key,
      overridesCursor,
      readMessage,
      activeKey: this.#getActiveOptionKey(),
      previous: this.#lastAnnouncedCount,
      timer: discourseLater(
        () => this.#resolvePendingCount(),
        RESULT_REPORT_DELAY
      ),
    };
  }
}
