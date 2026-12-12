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
  if (typeof args.fixed.filterBy === "function") {
    return args.fixed.filterBy(record, term, args.config);
  }
  const text =
    args.fixed.filterBy == null
      ? (option.settings.label ?? record?.[args.fixed.labelField])
      : record?.[args.fixed.filterBy];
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
   * Whether a row not already held was discarded at the render cap. Merely filling the cap
   * exactly does not make the result truncated.
   */
  @tracked truncated = false;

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

/** The load a paged source last finished, by the query and reveal it answered. */
interface CompletedLoad {
  /** A filter change or reload starts a new query, so a reverted filter is still new. */
  query: PagedQuery;
  /** The filter the load answered. */
  filter: string;
  /** The reveal the load answered. */
  reveal: number;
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

  /**
   * The load that last **finished**, successfully or not. It outlives its query: until the
   * new query's first page lands, the difference is what makes it read as pending. A
   * rejection must stop reading as in flight (or `aria-busy` pins on and reveal dies), but
   * never implies there is data to show; that is {@link PagedQuery#settledReveal}.
   */
  @tracked completed: CompletedLoad | null = null;
}

/** A server source: pages a loader's answers per query, and tracks what is in flight. */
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
    /** Reads the optional server row ceiling. */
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
   * @returns The options, or a promise of them while a page loads.
   */
  rows(opts: SelectLoadRequest): SelectOption[] | Promise<SelectOption[]> {
    return this.#loadServerOptions(this.#state.filter, opts);
  }

  /** Whether the loader's latest call returned its answer rather than a promise. */
  answersSynchronously(): boolean {
    return this.#answeredSynchronously;
  }

  /**
   * The size of the result set: `undefined` once the query is visibly exhausted, the loaded
   * count when the source declared the set complete, and the declared total otherwise.
   */
  total(): number | undefined {
    const { complete, loadedCount, total, truncated, visiblyExhausted } =
      this.#state.query;
    if (visiblyExhausted) {
      return undefined;
    }
    return complete && !truncated ? loadedCount : total;
  }

  /** Whether a reveal can start now: no load is in flight and more options can load. */
  canRevealMore(): boolean {
    return !this.pending() && this.mayGrow();
  }

  /** Whether more options can still load for the query, below `@maxLoaded`. */
  mayGrow(): boolean {
    const maxLoaded = this.#getMaxLoaded();
    const query = this.#state.query;
    return (
      !query.exhausted &&
      !query.visiblyExhausted &&
      (maxLoaded == null || query.loadedCount < maxLoaded)
    );
  }

  /**
   * Whether `@maxLoaded` rose above a page it cut short. The rows it dropped are fetched again
   * only by a fresh query, since the next page starts after them.
   */
  capRaisedPastCut(): boolean {
    const maxLoaded = this.#getMaxLoaded();
    const query = this.#state.query;
    return (
      query.truncated && (maxLoaded == null || maxLoaded > query.options.length)
    );
  }

  /** Whether `@maxLoaded` stopped loading while the source still has more. */
  atCapWithMore(): boolean {
    const maxLoaded = this.#getMaxLoaded();
    const { exhausted, loadedCount, total, truncated, visiblyExhausted } =
      this.#state.query;
    if (maxLoaded == null || visiblyExhausted) {
      return false;
    }
    return (
      truncated ||
      (loadedCount >= maxLoaded &&
        !exhausted &&
        (total == null || loadedCount < total))
    );
  }

  /** Whether a load is in flight that the last finished load did not answer. */
  pending(): boolean {
    const { completed } = this.#state;
    return (
      completed != null &&
      !(
        this.#sameQuery(completed) &&
        completed.reveal === this.#state.query.reveal
      )
    );
  }

  /** Whether no load has finished yet, so the first page is still on its way. */
  awaitingFirstPage(): boolean {
    return this.#state.completed == null;
  }

  /** Whether the load in flight reveals more of the query the last finished load answered. */
  revealPending(): boolean {
    return this.pending() && this.#sameQuery(this.#state.completed!);
  }

  /** Whether the load in flight is for a new query rather than a reveal. */
  queryPending(): boolean {
    return (
      this.pending() && this.#state.completed!.filter !== this.#state.filter
    );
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
    if (query.request || input !== query.options.length) {
      return;
    }
    query.visible = visible;
    query.visibleMeasured = true;
  }

  /**
   * Starts a new query. The last finished load stays recorded, which is what makes the new
   * query read as pending until its first page lands.
   */
  reset(opts: { contextChanged?: boolean } = {}): void {
    const previous = this.#state.query;
    previous.startedAbort?.abort();
    const query = new PagedQuery();
    // Typing before the new source's first page lands must not bring the old rows back.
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
      query.replacesRows = wasSynchronous;
      return;
    }
    this.#acceptPage(query, answer as SelectLoadResult);
    this.#state.completed = { query, filter, reveal: query.reveal };
    query.settledReveal = query.reveal;
  }

  /** The current query's reveal count, which changes with each reveal. */
  revealToken(): number {
    return this.#state.query.reveal;
  }

  #loadServerOptions(
    filter: string,
    opts: SelectLoadRequest
  ): SelectOption[] | Promise<SelectOption[]> {
    const maxLoaded = this.#getMaxLoaded();
    const query = this.#state.query;
    if (
      query.request ||
      query.exhausted ||
      (maxLoaded != null && query.options.length >= maxLoaded) ||
      query.settledReveal === query.reveal
    ) {
      return query.options.slice(0, maxLoaded);
    }

    const key: CompletedLoad = { query, filter, reveal: query.reveal };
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
      return started ? started() : this.#callLoad(query, filter, opts);
    });
    query.request = request;
    query.latestRequest = request;
    // Release the handle on abort: a panel reopened before the abort settles would otherwise
    // hit the in-flight short-circuit and get the empty buffer as its answer.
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
    return this.#settleServerPage(query, request, key, opts.signal);
  }

  async #settleServerPage(
    query: PagedQuery,
    request: Promise<SelectLoadResult>,
    key: CompletedLoad,
    signal?: AbortSignal
  ): Promise<SelectOption[]> {
    let settled = false;
    try {
      const response = await request;
      if (signal?.aborted || query !== this.#state.query) {
        // A superseded settle answers with the current query's rows, never its own.
        return this.#state.query.options.slice(0, this.#getMaxLoaded());
      }

      this.#acceptPage(query, response);
      settled = true;

      return query.options.slice(0, this.#getMaxLoaded());
    } finally {
      if (query.request === request) {
        query.request = undefined;
      }
      if (query === this.#state.query && query.latestRequest === request) {
        // Rejection and abort finish the load too, or `aria-busy` stays on and reveal stops.
        // Only the latest request stamps, so a late abandoned one can't move the record back.
        this.#state.completed = key;
        if (settled) {
          // Only a success lets the next `loadOptions` answer from the buffer; a failed reveal
          // must be asked again.
          query.settledReveal = key.reveal;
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
    const truncated = this.#appendServerOptions(query, options);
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
    // Assigned rather than accumulated: filling the cap stops the next fetch outright, so
    // no page can follow a truncating one within a query.
    query.truncated = truncated;
    query.exhausted = !moreDeclared || ceilingReached || query.barrenPages >= 2;
    query.loadedCount = query.options.length;
  }

  #appendServerOptions(
    query: PagedQuery,
    options: readonly SelectOption[]
  ): boolean {
    const accepted = new Map<string, SelectOption>();
    const truncated = this.#appendEach(query, options, accepted);
    if (accepted.size) {
      this.#onAccept(accepted);
    }
    return truncated;
  }

  #appendEach(
    query: PagedQuery,
    options: readonly SelectOption[],
    accepted: Map<string, SelectOption>
  ): boolean {
    const maxLoaded = this.#getMaxLoaded();
    for (const option of options) {
      const key = this.#keyOf(option);
      if (key != null && query.keys.has(key)) {
        continue;
      }

      if (maxLoaded != null && query.options.length >= maxLoaded) {
        // One discarded unique row proves truncation without scanning the rest of the page.
        return true;
      }

      query.options.push(option);
      if (key != null) {
        query.keys.add(key);
        accepted.set(key, option);
      }
    }

    return false;
  }

  /** Whether a finished load answered the current query. */
  #sameQuery(load: CompletedLoad): boolean {
    return load.query === this.#state.query;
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
