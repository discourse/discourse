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
  options: readonly SelectOption[];
  total?: number;
  hasMore?: boolean;
  cursor?: unknown;
}

/**
 * The full client-side option set (empty for a server source), used both for local
 * filtering and to resolve a value's record without a fetch.
 */
export function localOptions(args: SelectArgsView): readonly SelectOption[] {
  if (args.isAsync) {
    return [];
  }
  const resolved =
    typeof args.options === "function"
      ? args.options(args.config)
      : args.options;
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
  if (typeof args.filterBy === "function") {
    return args.filterBy(record, term, args.config);
  }
  const text =
    args.filterBy == null
      ? (option.settings.label ?? record?.[args.labelField])
      : record?.[args.filterBy];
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
   * Whether the source asserted that what it returned is the whole set — by declaring no
   * more pages, or by staying silent, which the contract treats as the same claim. Kept
   * distinct from {@link exhausted} because paging can also stop for reasons that say
   * nothing about size (the barren-page brake, a reported ceiling), and those must never
   * become a factual set size for assistive technology.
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
  keys = new Set<string>();
  offset = 0;
  cursor?: unknown;
  page = 1;
  pageSize?: number;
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
  filter: string;
  nonce: number;
  reveal: number;
}

/**
 * Private, fixed-shape reactive state for a {@link SelectEngine}. Declaring the fields
 * on a small class (rather than a `trackedObject`) enforces the shape and keeps
 * standard `@tracked` semantics; the instance is held in a `#`-private field, so it is
 * unreachable from outside the engine. Note there is deliberately no `selection` here:
 * the value is controlled by the parent (see {@link SelectEngine}).
 */
export class SelectState {
  /** Mirrors only asynchronous updates so synchronous work never invalidates a render. */
  @tracked update: UpdateRecord | null = null;

  /** The current filter/search term. */
  @tracked filter = "";

  /**
   * Bumped by {@link SelectEngine#reload} to force the list to re-fetch even when the
   * filter is unchanged (e.g. an "AI suggestions" flow).
   */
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

export interface SelectSource {
  /** Whether the latest answer arrived without a promise, so a filter change need not wait. */
  answersSynchronously(): boolean;
  /** Records a rendered source's transformed option count, built from `input` raw rows. */
  noteVisible(visible: number, input: number): void;
  rows(opts: SelectLoadRequest): SelectOption[] | Promise<SelectOption[]>;
  total(): number | undefined;
  canRevealMore(): boolean;
  /** Whether later rows may still arrive for this query, whether or not a page is in flight. */
  mayGrow(): boolean;
  atCapWithMore(): boolean;
  pending(): boolean;
  awaitingFirstPage(): boolean;
  revealPending(): boolean;
  queryPending(): boolean;
  revealMore(): boolean;
  /** The options the source holds now, for parsing pastes. */
  knownOptions(): readonly SelectOption[];
  reset(): void;
  revealToken(): number;
  reactiveOptions(): readonly SelectOption[];
}

export class LocalSource implements SelectSource {
  #filtered: () => readonly SelectOption[];
  #all: () => readonly SelectOption[];

  constructor(opts: {
    filtered: () => readonly SelectOption[];
    all: () => readonly SelectOption[];
  }) {
    this.#filtered = opts.filtered;
    this.#all = opts.all;
  }

  /** The whole client list: the query narrows it when rows are built, outside async data. */
  rows(): SelectOption[] {
    return this.#all() as SelectOption[];
  }

  answersSynchronously(): boolean {
    return true;
  }

  /** Client sources have no paging progress to measure. */
  noteVisible(): void {}

  total(): number {
    return this.#filtered().length;
  }

  canRevealMore(): boolean {
    return false;
  }

  mayGrow(): boolean {
    return false;
  }

  atCapWithMore(): boolean {
    return false;
  }

  pending(): boolean {
    return false;
  }

  awaitingFirstPage(): boolean {
    return false;
  }

  revealPending(): boolean {
    return false;
  }

  queryPending(): boolean {
    return false;
  }

  revealMore(): boolean {
    return false;
  }

  knownOptions(): readonly SelectOption[] {
    return this.#all();
  }

  reset(): void {}

  revealToken(): number {
    return 0;
  }

  reactiveOptions(): readonly SelectOption[] {
    return this.#all();
  }
}

export class PagedSource implements SelectSource {
  /** Resolves the source for the first request of each query. */
  #resolveLoad: (filter: string) => NonNullable<SelectEngineInit["load"]>;
  #state: SelectState;
  #keyOf: (option: SelectOption) => string | null;
  #wrap: (entries: readonly SelectOptionLike[]) => readonly SelectOption[];
  #getMaxLoaded: () => number | undefined;
  #onAccept: (accepted: ReadonlyMap<string, SelectOption>) => void;

  /** Whether the loader's latest call returned its answer rather than a promise. It outlives its query. */
  #answeredSynchronously = false;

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

  rows(opts: SelectLoadRequest): SelectOption[] | Promise<SelectOption[]> {
    return this.#loadServerOptions(this.#state.filter, opts);
  }

  answersSynchronously(): boolean {
    return this.#answeredSynchronously;
  }

  total(): number | undefined {
    const { complete, loadedCount, total, truncated, visiblyExhausted } =
      this.#state.query;
    if (visiblyExhausted) {
      return undefined;
    }
    return complete && !truncated ? loadedCount : total;
  }

  canRevealMore(): boolean {
    return !this.pending() && this.mayGrow();
  }

  mayGrow(): boolean {
    const maxLoaded = this.#getMaxLoaded();
    const query = this.#state.query;
    return (
      !query.exhausted &&
      !query.visiblyExhausted &&
      (maxLoaded == null || query.loadedCount < maxLoaded)
    );
  }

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

  queryPending(): boolean {
    return (
      this.pending() && this.#state.completed!.filter !== this.#state.filter
    );
  }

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
  reset(): void {
    this.#state.query = new PagedQuery();
  }

  revealToken(): number {
    return this.#state.query.reveal;
  }

  reactiveOptions(): readonly SelectOption[] {
    return [];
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

    const key: CompletedLoad = {
      filter,
      nonce: this.#state.nonce,
      reveal: query.reveal,
    };
    const { offset, cursor, page, pageSize: limit } = query;
    // Started after the current task rather than inside it: this runs during render, where a
    // loader writing tracked state would fail the render and its tracked reads would turn into
    // reload triggers. A request abandoned or reset before it starts is never sent.
    const request = Promise.resolve().then(() => {
      if (opts.signal?.aborted || query !== this.#state.query) {
        return [];
      }
      query.load ??= this.#resolveLoad(filter);
      const result = query.load(filter, {
        ...opts,
        offset,
        limit,
        cursor,
        page,
      });
      this.#answeredSynchronously =
        typeof (result as PromiseLike<unknown>)?.then !== "function";
      return result;
    });
    query.request = request;
    query.latestRequest = request;
    // An abandoned request must not keep answering for the one that replaces it. The consumer
    // aborts on teardown, so a panel closed mid-flight and reopened before the abort settles
    // would otherwise hit the in-flight short-circuit above and be handed the accumulator —
    // empty, on a first page — as a synchronous answer, leaving the query reading "no results"
    // with nothing left to re-ask. Releasing the handle is enough: the query deliberately
    // stays current, so the settle below still records the load as finished unless a retry
    // has started since (see its comment).
    opts.signal?.addEventListener(
      "abort",
      () => {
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

      // Reachable only under `hasMore: true`, since silence now ends paging on its own. It is
      // the residual brake on a source that claims more forever: tolerating one barren page
      // still supports overlapping pages, and the second stops it.
      query.barrenPages = added === 0 ? query.barrenPages + 1 : 0;

      // Against *deduped* rows: the raw cursor outruns them whenever pages overlap, and
      // comparing it here would strand the tail.
      const ceilingReached =
        knownTotal != null && query.options.length >= knownTotal;

      // Silence means the set is complete, so only an affirmative signal buys another fetch.
      // An explicit `hasMore: false` is terminal whatever `total` says: a source may report 99
      // matches while permitting only 5, and those 5 are all the user can ever navigate to.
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
      query.exhausted =
        !moreDeclared || ceilingReached || query.barrenPages >= 2;
      query.loadedCount = query.options.length;
      settled = true;

      return query.options.slice(0, this.#getMaxLoaded());
    } finally {
      if (query.request === request) {
        query.request = undefined;
      }
      if (query === this.#state.query && query.latestRequest === request) {
        // Completion covers rejection AND abort: this request is over either way. Skipping
        // it on abort left the record behind the live load forever, pinning `aria-busy` on
        // and making `canRevealMore` permanently false — the list could never be revealed
        // again. Only the latest request stamps: an abandoned one that settles after its
        // retry and a later reveal would otherwise move the record back to its own load.
        this.#state.completed = key;
        if (settled) {
          // Only a success may authorise reusing the accumulator. Marking a failed reveal
          // settled would make the next `loadItems` hand back the empty buffer instead of
          // the rejection, replacing the error UI (and its retry) with an empty list.
          query.settledReveal = key.reveal;
        }
      }
    }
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

  /** Whether a finished load answered the current filter and reload. */
  #sameQuery(load: CompletedLoad): boolean {
    return (
      load.filter === this.#state.filter && load.nonce === this.#state.nonce
    );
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
