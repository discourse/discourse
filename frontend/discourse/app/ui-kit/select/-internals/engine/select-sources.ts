import { tracked } from "@glimmer/tracking";
import { assert } from "@ember/debug";
import type {
  SelectEngineInit,
  SelectLoadRequest,
  SelectLoadResult,
  SelectRecord,
} from "discourse/ui-kit/select/select-engine";
import type SelectArgsView from "./select-args.ts";
import { assertOptionsList } from "./select-args.ts";
import type { SelectOption, SelectOptionLike } from "./select-option.ts";
import type { UpdateRecord } from "./selection-updates.ts";

/** A page as the source holds it: options, with the paging facts the loader declared. */
interface SelectLoadedPage {
  /** The page's options, wrapped. */
  options: readonly SelectOption[];
  /** The size of the whole set, when the loader declared one. */
  total?: number;
  /** Whether the loader declared more pages. */
  hasMore?: boolean;
  /** The cursor to send with the next request. */
  cursor?: unknown;
}

/**
 * The full client-side option set (empty for a server source), used both for local
 * filtering and to resolve a value's record without a fetch.
 */
export function localOptions(args: SelectArgsView): readonly SelectOption[] {
  if (args.fixed.isAsync) {
    return [];
  }
  const resolved =
    typeof args.live.options === "function"
      ? args.live.options(args.config)
      : args.live.options;
  assertOptionsList(resolved);
  return args.wrapEntries(resolved);
}

/**
 * The client options a query displays, before content steps run. `filterBy` sees each key's
 * record; the default match reads the option's own explicit label, then the record's label field.
 *
 * @param args - The engine's args.
 * @param filter - The query.
 * @param recordOf - The record an option's key stands for.
 * @param options - The options to filter.
 */
export function filterLocal(
  args: SelectArgsView,
  filter: string,
  recordOf: (option: SelectOption) => SelectRecord,
  options: readonly SelectOption[]
): readonly SelectOption[] {
  if (!filter) {
    return options;
  }
  const term = filter.toLowerCase();
  return options.filter((option) =>
    matchesFilter(args, option, recordOf(option), term)
  );
}

function matchesFilter(
  args: SelectArgsView,
  option: SelectOption,
  record: SelectRecord,
  term: string
): boolean {
  if (typeof args.live.filterBy === "function") {
    return args.live.filterBy(record, term, args.config);
  }
  const text =
    args.live.filterBy == null
      ? (option.settings.label ?? record?.[args.labelField])
      : record?.[args.live.filterBy];
  return String(text ?? "")
    .toLowerCase()
    .includes(term);
}

/**
 * Everything one query of a paged source owns: its pages, its paging facts and its requests. A
 * new filter or a reload replaces the whole object, so nothing a query held can answer for the
 * next one, and a request compares its query with the current one to know it is superseded.
 */
export class PagedQuery {
  /** Advances the request context each time the user reveals more of this query. */
  @tracked reveal = 0;

  /** The server's true result count when it reports one. */
  @tracked total?: number;

  /** Whether the query has no page left to reveal. */
  @tracked exhausted = false;

  /** Whether consecutive reveals stopped adding visible options. */
  @tracked visiblyExhausted = false;

  /**
   * Whether the source said this is the whole set, by declaring no more pages or by declaring
   * nothing. Paging can also stop for other reasons, which never size the set.
   */
  @tracked complete = false;

  /**
   * How many deduped rows the query holds. Mirrors the untracked buffer's length so the
   * gating getters depend on real tracked state rather than reading the buffer.
   */
  @tracked loadedCount = 0;

  /**
   * The reveal whose page **succeeded**, or `null` before the first one. Gates answering from
   * {@link options} without asking, so a failed load never passes its empty buffer off as a
   * result. Written only after an await, never during render.
   */
  @tracked settledReveal: number | null = null;

  /** The reveal whose request failed, so it is answered with an error rather than owed. */
  @tracked rejectedReveal: number | null = null;

  /** The deduped options received so far. */
  options: SelectOption[] = [];

  /** The normalized keys of `options`, so a value repeated on a later page is dropped. */
  keys = new Set<string>();

  /** The raw offset for the next request: every row received so far, repeats included. */
  offset = 0;

  /** The cursor the last page returned, sent with the next request. */
  cursor?: unknown;

  /** The 1-based number of the next page to request. */
  page = 1;

  /** The page length to request, taken from the first page that returned rows. */
  pageSize?: number;

  /** Consecutive pages that added no new option. The second one stops paging. */
  barrenPages = 0;

  /** Consecutive measured reveals that added no visible options. */
  barrenReveals = 0;

  /** Option count from the latest settled build. */
  visible?: number;

  /** Option count when the previous reveal began, if it had been built. */
  visibleAtReveal?: number;

  /** Whether settled rows have been built since the previous reveal. */
  visibleMeasured = false;

  /** The query's loader, reused by its reveals and retries. */
  load?: NonNullable<SelectEngineInit["load"]>;

  /**
   * The loader's answer when {@link PagedSource#loadNow} got a promise or a throw. The query's
   * first request reports it instead of asking again.
   */
  started?: () => ReturnType<NonNullable<SelectEngineInit["load"]>>;

  /**
   * Cancels the request behind {@link PagedQuery#started}. It aborts when the query is replaced,
   * or when the list's own request, which takes the answer over, is aborted.
   */
  startedAbort?: AbortController;

  /**
   * Whether the rows on screen came from another source than this query's, and no page has
   * answered it yet: after a change of `@loadContext`, or a synchronous answer followed by a
   * promise. Those rows are invalid.
   */
  replacesRows = false;

  /** The request in flight, released when it settles or is aborted. */
  request?: Promise<SelectLoadResult>;

  /**
   * The request this query started last. An abort releases {@link request} but not this, so
   * only the latest request, abandoned or not, may mark the load complete.
   */
  latestRequest?: Promise<SelectLoadResult>;
}

/** The engine's tracked state. The value is not here: the parent controls it. */
export class SelectState {
  /** Mirrors only asynchronous updates so synchronous work never invalidates a render. */
  @tracked update: UpdateRecord | null = null;

  /** The current filter text. */
  @tracked filter = "";

  /** Bumped by {@link SelectEngine#reload} to refetch the current filter. */
  @tracked nonce = 0;

  /** The paged source's current query. */
  @tracked query = new PagedQuery();
}

/**
 * A server source: pages a loader's answers per query, and tracks what is in flight.
 *
 * `@maxLoaded` limits the rows shown, not the rows fetched. The loader is never told the cap, so
 * a page can bring more rows than the list shows, and the source keeps them all.
 *
 * Lowering the cap then needs no request. Raising it shows the kept rows, then pages on from the
 * same offset or cursor. The cap is never read while a page loads: a change there would re-run or
 * abort the request, and a debounced load would never see it.
 */
export class PagedSource {
  /** Resolves the source for the first request of each query. */
  #resolveLoad: (filter: string) => NonNullable<SelectEngineInit["load"]>;
  #state: SelectState;
  #keyOf: (option: SelectOption) => string | null;
  #wrap: (entries: readonly SelectOptionLike[]) => readonly SelectOption[];
  #getMaxLoaded: () => number | undefined;
  #onAccept: (accepted: ReadonlyMap<string, SelectOption>) => void;

  /**
   * Whether the loader's latest call returned its answer rather than a promise. It outlives its
   * query.
   */
  #answeredSynchronously = false;

  /**
   * @param opts - How to find the query's loader, the engine state, and how to key and wrap
   *   options.
   */
  constructor(opts: {
    /** Resolves a query's loader outside render, when its first request starts. */
    resolveLoad: (filter: string) => NonNullable<SelectEngineInit["load"]>;
    state: SelectState;
    keyOf: (option: SelectOption) => string | null;
    /** Wraps a page's entries as options when it arrives. */
    wrap: (entries: readonly SelectOptionLike[]) => readonly SelectOption[];
    /** Reads the optional cap on the rows shown, normalized. */
    getMaxLoaded?: () => number | undefined;
    /**
     * Receives the keyed options a settled page added, after the await, so a write there never
     * lands during render.
     */
    onAccept?: (accepted: ReadonlyMap<string, SelectOption>) => void;
  }) {
    this.#resolveLoad = opts.resolveLoad;
    this.#state = opts.state;
    this.#keyOf = opts.keyOf;
    this.#wrap = opts.wrap;
    this.#getMaxLoaded = opts.getMaxLoaded ?? (() => undefined);
    this.#onAccept = opts.onAccept ?? (() => {});
  }

  /**
   * The query's options so far. Starts a request when the current reveal hasn't loaded yet.
   *
   * @param opts - The load request, with its abort signal.
   * @param settle - Awaited after the page answers and before it is stored.
   * @returns The options, or a promise of them while a page loads.
   */
  rows(
    opts: SelectLoadRequest,
    settle?: () => Promise<void> | undefined
  ): SelectOption[] | Promise<SelectOption[]> {
    return this.#loadServerOptions(this.#state.filter, opts, settle);
  }

  /** Whether the loader's latest call returned its answer rather than a promise. */
  answersSynchronously(): boolean {
    return this.#answeredSynchronously;
  }

  /**
   * The size of the result set a reader can reach: `undefined` once the query is visibly
   * exhausted, the loaded count when the source declared the set complete (`undefined` when the
   * cap hides some of it), and the declared total otherwise.
   */
  total(): number | undefined {
    const { complete, loadedCount, total, visiblyExhausted } =
      this.#state.query;
    if (visiblyExhausted) {
      return undefined;
    }
    if (!complete) {
      return total;
    }
    return this.shownCount() < loadedCount ? undefined : loadedCount;
  }

  /** How many of the query's rows the cap lets the list show. */
  shownCount(): number {
    return this.#capped(this.#state.query.loadedCount);
  }

  /** Whether a reveal can start now: no load is in flight and more options can load. */
  canRevealMore(): boolean {
    return !this.pending() && this.mayGrow();
  }

  /** Whether more options can still load for the query. The cap stops paging here. */
  mayGrow(): boolean {
    const maxLoaded = this.#getMaxLoaded();
    const query = this.#state.query;
    return (
      !query.exhausted &&
      !query.visiblyExhausted &&
      (maxLoaded == null || query.loadedCount < maxLoaded)
    );
  }

  /** Whether the cap hides rows, or stopped paging while the source still has more. */
  atCapWithMore(): boolean {
    const maxLoaded = this.#getMaxLoaded();
    const { exhausted, loadedCount, total, visiblyExhausted } =
      this.#state.query;
    if (maxLoaded == null) {
      return false;
    }
    return (
      loadedCount > maxLoaded ||
      (!visiblyExhausted &&
        loadedCount >= maxLoaded &&
        !exhausted &&
        (total == null || loadedCount < total))
    );
  }

  /**
   * Whether the current query's latest page is still owed: neither answered nor failed. A
   * request that was aborted leaves it owed, so reopening the list reads as loading.
   */
  pending(): boolean {
    const { reveal, settledReveal, rejectedReveal } = this.#state.query;
    return settledReveal !== reveal && rejectedReveal !== reveal;
  }

  /** Whether the owed page adds to rows the query already has. */
  revealPending(): boolean {
    return this.pending() && this.#state.query.settledReveal != null;
  }

  /**
   * Starts revealing the next page. It doesn't when a request is in flight, nothing more can load,
   * or two reveals in a row showed nothing new.
   *
   * @returns Whether a reveal started.
   */
  revealMore(): boolean {
    const query = this.#state.query;
    // `request` is the authoritative in-flight check and is read directly because this runs
    // from an action, never during render. `canRevealMore` is its reactive counterpart for
    // gating the sentinel.
    if (query.request || !this.canRevealMore()) {
      return false;
    }

    if (
      query.visibleMeasured &&
      query.visible != null &&
      query.visibleAtReveal != null
    ) {
      query.barrenReveals =
        query.visible > query.visibleAtReveal ? 0 : query.barrenReveals + 1;
      if (query.barrenReveals >= 2) {
        query.visiblyExhausted = true;
        return false;
      }
    }
    query.visibleAtReveal = query.visible;
    query.visibleMeasured = false;
    query.reveal++;
    return true;
  }

  /** The options the query has loaded so far. */
  knownOptions(): readonly SelectOption[] {
    return this.#state.query.options;
  }

  /** Ignores retained rows both during a request and before its new rows reach the list. */
  noteVisible(visible: number, input: number): void {
    const query = this.#state.query;
    if (query.request || input !== this.#capped(query.options.length)) {
      return;
    }
    query.visible = visible;
    query.visibleMeasured = true;
  }

  /** Starts a new query, which reads as pending until its first page lands. */
  reset(opts: { contextChanged?: boolean } = {}): void {
    const previous = this.#state.query;
    previous.startedAbort?.abort();
    const query = new PagedQuery();
    // Typing before the new source's first page lands must not make the old rows pickable.
    query.replacesRows =
      !!opts.contextChanged ||
      (previous.replacesRows && previous.settledReveal == null);
    this.#state.query = query;
  }

  /**
   * Whether the current query, or one it replaced before any page landed, replaces rows from
   * another source.
   */
  replacesRows(): boolean {
    return this.#state.query.replacesRows;
  }

  /**
   * Asks the loader for the current query's first page now, outside render. A synchronous answer
   * is stored at once, so the list renders it instead of the previous query's rows. A promise or
   * a throw is left for the list's own request, so the loader is never asked twice. A promise
   * after a synchronous answer means the rows on screen came from another source.
   */
  loadNow(): void {
    const query = this.#state.query;
    const filter = this.#state.filter;
    const wasSynchronous = this.#answeredSynchronously;
    const controller = new AbortController();
    let answer: ReturnType<NonNullable<SelectEngineInit["load"]>>;
    try {
      answer = this.#callLoad(query, filter, { signal: controller.signal });
    } catch (error) {
      query.started = () => {
        throw error;
      };
      return;
    }
    if (!this.#answeredSynchronously) {
      // The list reads the promise only after its debounce. Until then a failure would have no
      // handler; the list still gets the rejection from `started`.
      Promise.resolve(answer).catch(() => {});
      query.started = () => answer;
      query.startedAbort = controller;
      query.replacesRows ||= wasSynchronous;
      return;
    }
    this.#acceptPage(query, answer as SelectLoadResult);
    query.settledReveal = query.reveal;
  }

  /** The current query's reveal count, which changes with each reveal. */
  revealToken(): number {
    return this.#state.query.reveal;
  }

  #loadServerOptions(
    filter: string,
    opts: SelectLoadRequest,
    settle?: () => Promise<void> | undefined
  ): SelectOption[] | Promise<SelectOption[]> {
    const query = this.#state.query;
    if (
      // A list brings its own signal and always gets its own request: the request in flight may
      // belong to a list that is about to go, as when the menu moves into a modal. During a
      // reveal, that list shows the full skeleton until the page lands (accepted, see README).
      (query.request && !opts.signal) ||
      query.exhausted ||
      query.settledReveal === query.reveal
    ) {
      return query.options.slice();
    }

    const reveal = query.reveal;
    const { started, startedAbort } = query;
    query.started = undefined;
    query.startedAbort = undefined;
    // Started after the current task rather than inside it: this runs during render, where a
    // loader writing tracked state would fail the render and its tracked reads would turn into
    // reload triggers. A request abandoned or reset before it starts is never sent.
    const request = Promise.resolve().then(() => {
      if (opts.signal?.aborted || query !== this.#state.query) {
        startedAbort?.abort();
        return [];
      }
      if (query.rejectedReveal === reveal) {
        // Asked again after a failure: the page is owed until this request answers.
        query.rejectedReveal = null;
      }
      return started ? started() : this.#callLoad(query, filter, opts);
    });
    query.request = request;
    query.latestRequest = request;
    // Release the handle on abort, so a reveal or a call without a signal doesn't wait on a
    // request nobody will answer.
    opts.signal?.addEventListener(
      "abort",
      () => {
        startedAbort?.abort();
        if (query.request === request) {
          query.request = undefined;
        }
      },
      { once: true }
    );
    return this.#settleServerPage(query, request, reveal, opts.signal, settle);
  }

  async #settleServerPage(
    query: PagedQuery,
    request: Promise<SelectLoadResult>,
    reveal: number,
    signal?: AbortSignal,
    settle?: () => Promise<void> | undefined
  ): Promise<SelectOption[]> {
    let outcome: "settled" | "rejected" | undefined;
    try {
      const response = await request;
      // Awaited only when there is a wait, so an answer that isn't held lands as soon as before.
      const held = settle?.();
      if (held) {
        await held;
      }
      if (
        signal?.aborted ||
        query !== this.#state.query ||
        query.latestRequest !== request
      ) {
        // A superseded settle answers with the current query's rows, never its own, so two
        // requests for one page can't both add it.
        return this.#state.query.options.slice();
      }

      this.#acceptPage(query, response);
      outcome = "settled";

      return query.options.slice();
    } catch (error) {
      outcome = "rejected";
      throw error;
    } finally {
      if (query.request === request) {
        query.request = undefined;
      }
      // Only the latest request records an outcome, so a late abandoned one can't. An aborted
      // request records none: its page is still owed.
      if (
        query === this.#state.query &&
        query.latestRequest === request &&
        !signal?.aborted
      ) {
        if (outcome === "settled") {
          query.settledReveal = reveal;
        } else if (outcome === "rejected") {
          // A failure ends the wait without data; a later `loadOptions` asks again.
          query.rejectedReveal = reveal;
        }
      }
    }
  }

  /** Calls the query's loader for its next page and notes whether it answered synchronously. */
  #callLoad(
    query: PagedQuery,
    filter: string,
    opts: SelectLoadRequest
  ): ReturnType<NonNullable<SelectEngineInit["load"]>> {
    query.load ??= this.#resolveLoad(filter);
    const { offset, cursor, page, pageSize: limit } = query;
    const result = query.load(filter, { ...opts, offset, limit, cursor, page });
    this.#answeredSynchronously =
      typeof (result as PromiseLike<unknown>)?.then !== "function";
    return result;
  }

  /** Adds a loaded page to the query and updates its paging facts. */
  #acceptPage(query: PagedQuery, response: SelectLoadResult): void {
    const { options, total, hasMore, cursor } =
      this.#unwrapLoadResult(response);
    const knownTotal = total ?? query.total;
    const before = query.options.length;
    query.pageSize ??= options.length || undefined;
    this.#appendServerOptions(query, options);
    query.offset += options.length;
    query.cursor = cursor;
    query.page++;
    const added = query.options.length - before;

    // Only a source that keeps declaring more (`hasMore: true`, or a `total` above what is
    // loaded) gets here. One barren page is tolerated for overlapping pages; the second
    // stops paging.
    query.barrenPages = added === 0 ? query.barrenPages + 1 : 0;

    // Against *deduped* rows: the raw cursor outruns them whenever pages overlap, and
    // comparing it here would strand the tail.
    const ceilingReached =
      knownTotal != null && query.options.length >= knownTotal;

    // Another page needs `hasMore: true`, or no `hasMore` and a total above the loaded count.
    // `hasMore: false` always ends paging, whatever `total` says.
    const moreDeclared =
      hasMore === true ||
      (hasMore == null &&
        knownTotal != null &&
        query.options.length < knownTotal);

    query.total = knownTotal;
    // Silence is an assertion of completeness, so it may size the set. The extra guard is
    // narrower than it looks: it only catches a source that replayed pages and *then*
    // declared completeness, which has already proven it cannot be trusted to count.
    query.complete = !moreDeclared && query.barrenPages < 2;
    query.exhausted = !moreDeclared || ceilingReached || query.barrenPages >= 2;
    query.loadedCount = query.options.length;
  }

  #appendServerOptions(
    query: PagedQuery,
    options: readonly SelectOption[]
  ): void {
    const accepted = new Map<string, SelectOption>();
    for (const option of options) {
      const key = this.#keyOf(option);
      if (key != null && query.keys.has(key)) {
        continue;
      }
      query.options.push(option);
      if (key != null) {
        query.keys.add(key);
        accepted.set(key, option);
      }
    }
    if (accepted.size) {
      this.#onAccept(accepted);
    }
  }

  #capped(count: number): number {
    const maxLoaded = this.#getMaxLoaded();
    return maxLoaded == null ? count : Math.min(count, maxLoaded);
  }

  #unwrapLoadResult(response: SelectLoadResult): SelectLoadedPage {
    if (Array.isArray(response)) {
      return { options: this.#wrap(response) };
    }
    assert(
      "DSelect: a loader answers with records, or `{ options, total, hasMore, cursor }`; " +
        "`{ items }` is the old shape.",
      response == null ||
        Array.isArray(response.options) ||
        !("items" in (response as object))
    );
    return { ...response, options: this.#wrap(response?.options ?? []) };
  }
}
