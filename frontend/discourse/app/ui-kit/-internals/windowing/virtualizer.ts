/*
 * This is the only module in the app that imports the windowing engine. Plugins,
 * themes, and other core code go through `DVirtualList` and this module so the
 * engine stays swappable behind this boundary.
 *
 * The dependency is pinned to an exact version because the adapter relies on
 * framework hooks that can shift between minor releases. Gate upgrades on the
 * ui-kit virtualizer test suite.
 */
import {
  defaultRangeExtractor,
  elementScroll,
  measureElement,
  observeElementOffset,
  observeElementRect,
  type Rect,
  Virtualizer,
} from "@tanstack/virtual-core";

/* The narrow contract consumers hold. Engine types stay inside this module. */

/** A row key: an item's own primitive value, or a generated identity key. */
export type VirtualKey = number | string | bigint;

/** The indices of the first and last rows in the rendered window. */
export interface VisibleRange {
  startIndex: number;
  endIndex: number;
}

/** A {@link VisibleRange} with the overscan and total count it was computed from. */
export interface VirtualRange extends VisibleRange {
  overscan: number;
  count: number;
}

/** A row the engine has placed: its key, index, and measured or estimated box. */
export interface VirtualItem {
  key: VirtualKey;
  index: number;
  start: number;
  end: number;
  size: number;
  lane: number;
}

/** How to place a row in the viewport, and how to animate getting there. */
export interface VirtualizerScrollOptions {
  align?: "start" | "center" | "end" | "auto";
  behavior?: ScrollBehavior;
}

/** The options a caller supplies. The element-adapter plumbing is added here. */
export interface VirtualizerOptions {
  anchorTo: "start" | "end";
  count: number;
  getScrollElement: () => HTMLDivElement | null;
  estimateSize: (index: number) => number;
  getItemKey: (index: number) => VirtualKey;
  overscan: number;
  onChange: () => void;
  followOnAppend: boolean;
  scrollEndThreshold?: number;
  /** Empty space before the first row, in pixels. Row offsets include it. */
  paddingStart?: number;
  /** Empty space after the last row, in pixels. The total size includes it. */
  paddingEnd?: number;
  /** Space reserved above a revealed row by leading sticky rows, in pixels. */
  scrollPaddingStart?: number;
  /** Space kept below a row revealed at the end of the viewport, in pixels. */
  scrollPaddingEnd?: number;
  rangeExtractor?: (range: VirtualRange) => number[];
  /**
   * Runs before the engine takes each new viewport size: once on mount, on every
   * resize, and on {@link remeasureViewport}. Use it to re-read anything that
   * depends on the viewport's size.
   */
  onViewportMeasure?: () => void;
  /**
   * Whether a row the engine would align by its end aligns by its start instead.
   * The engine asks again each time it re-aims a jump, so `size` is the row's
   * latest measurement rather than its estimate.
   */
  alignToStart?: (index: number, size: number) => boolean;
}

/**
 * The element-backed virtualizer as callers see it. Options are re-synced with
 * {@link updateElementVirtualizer}, never by calling the engine directly.
 */
export interface VirtualizerApi {
  range: VisibleRange | null;
  isScrolling: boolean;
  /** The viewport the engine measures and scrolls. Null until it mounts. */
  scrollElement: HTMLElement | null;

  /**
   * The engine's cached scroll offset (px). Null until the first measure. The
   * element's real `scrollTop` is the source of truth; this can drift from it
   * when the browser clamps a scroll the engine never observed.
   */
  scrollOffset: number | null;
  _didMount(): () => void;
  _willUpdate(): void;
  getTotalSize(): number;
  getVirtualItems(): VirtualItem[];
  /** Whether the scroll offset is within `scrollEndThreshold` of the end. */
  isAtEnd(): boolean;
  /** The viewport as the engine last measured it. Null until it mounts. */
  readonly scrollRect: { readonly height: number } | null;
  readonly options: { readonly scrollEndThreshold: number };
  measure(): void;
  measureElement(element: HTMLElement | null): void;
  scrollToIndex(index: number, options?: VirtualizerScrollOptions): void;
  scrollToOffset(
    offset: number,
    options?: Pick<VirtualizerScrollOptions, "behavior">
  ): void;
}

type ElementEngine = Virtualizer<HTMLElement, HTMLElement>;

let VIRTUALIZATION_ENABLED = true;

/**
 * Test hook: render every item instead of a window. A `setupRenderingTest`
 * container has no real scroll/layout height, so the virtualizer would compute an
 * empty window and rows would never render. Toggling this off makes `DVirtualList`
 * yield all items in normal flow. Mirrors `disableLoadMoreObserver()`.
 *
 * `tests/setup-tests.js` disables virtualization for EVERY test and re-enables it
 * in teardown, so the render-all fallback is the default a test sees. A test that
 * needs the real engine opts in with {@link enableVirtualization}.
 *
 * Opting out is opting out of coverage: the fallback is a genuinely different code
 * path, in which the row index and the item can never disagree. Any consumer whose
 * behaviour depends on windowing needs its own companion module that opts back in,
 * or its suite proves nothing about what ships.
 *
 * The flag is read at render time and is not reactive, so it must be set before the
 * first render of a `DVirtualList`; flipping it afterwards does not re-render one
 * that already mounted.
 */
export function disableVirtualization() {
  VIRTUALIZATION_ENABLED = false;
}

/** Restore real windowing after {@link disableVirtualization}. */
export function enableVirtualization() {
  VIRTUALIZATION_ENABLED = true;
}

/** Whether rows are windowed. False means the render-all fallback is active. */
export function isVirtualizationEnabled(): boolean {
  return VIRTUALIZATION_ENABLED;
}

const STABLE_KEYS = new WeakMap<object, string>();

/**
 * Keys for symbol items. A strong map, unlike the object one, so a symbol used as
 * an item is retained for the life of the tab. Acceptable because symbols are
 * sentinel values a consumer defines a fixed number of, not per-row data — but it
 * is the one entry here that does not release.
 */
const STABLE_SYMBOL_KEYS = new Map<symbol, string>();

const KEY_NAMESPACE = "d-virtual-list:key:";
let stableKeyCounter = 0;

/**
 * An immutable per-object identity key for virtual rows — the DEFAULT keying,
 * used when a consumer does not pass a `@key` field.
 *
 * By default we do NOT key on a domain id: a consumer can mutate an item's id in
 * place (e.g. an optimistic row created with a temporary id, then reconciled to a
 * server id on confirmation), which would orphan the row's measured height and
 * snap it back to its estimate. Object identity is stable across such a mutation.
 *
 * A consumer whose ids are immutable AND who rebuilds its item objects each render
 * (so object identity is NOT stable) should instead pass `@key` — see {@link keyFor}.
 */
export function stableKeyFor(item: unknown): VirtualKey {
  const type = typeof item;

  if (type === "string") {
    // `type` is an alias of `typeof item`, which TypeScript does not narrow through.
    return (item as string).startsWith(KEY_NAMESPACE)
      ? `${KEY_NAMESPACE}${item as string}`
      : (item as string);
  }

  if (type === "number" || type === "bigint") {
    return item as number | bigint;
  }

  if (type === "boolean" || item === null || type === "undefined") {
    return `${KEY_NAMESPACE}${type}:${String(item)}`;
  }

  if (type === "symbol") {
    let key = STABLE_SYMBOL_KEYS.get(item as symbol);
    if (key === undefined) {
      key = `${KEY_NAMESPACE}symbol:${++stableKeyCounter}`;
      STABLE_SYMBOL_KEYS.set(item as symbol, key);
    }
    return key;
  }

  // Every primitive returned above, so `item` is an object or a function here.
  let key = STABLE_KEYS.get(item as object);
  if (key === undefined) {
    key = `${KEY_NAMESPACE}object:${++stableKeyCounter}`;
    STABLE_KEYS.set(item as object, key);
  }
  return key;
}

/**
 * The row key for an item, given an optional `@key` FIELD NAME. Field values are
 * routed through {@link stableKeyFor} so a domain value inherits its namespace
 * escaping and can never collide with a generated object key.
 *
 * The field value must be UNIQUE per logical row: two rows sharing one value
 * alias to one key (a duplicate `{{#each}}` key and shared measurement), exactly
 * as two `===` items would. A row whose field is ABSENT is not treated that way —
 * it falls back to identity keying, because otherwise every such row would
 * collapse onto the single key that a nullish value normalizes to, which is a
 * collision the consumer never asked for and cannot see.
 *
 * The single source of truth for both keying paths (the modifier's `getItemKey`
 * and the component's render-all fallback), so the two can never drift.
 */
export function keyFor(item: unknown, field?: string): VirtualKey {
  if (field != null && item != null && typeof item === "object") {
    const value = (item as Record<string, unknown>)[field];
    return value == null ? stableKeyFor(item) : stableKeyFor(value);
  }
  return stableKeyFor(item);
}

/**
 * The engine's viewport-rect callbacks, keyed by engine.
 *
 * The engine reads its viewport once as it mounts and then only from a ResizeObserver, whose
 * delivery is the browser's to schedule. A consumer that changes the viewport's size itself —
 * an overlay being positioned, say — knows the recorded rect is stale immediately, and holding
 * the callback lets it say so. `measure()` is not that lever: it clears the item-size cache and
 * never re-reads the viewport.
 */
const RECT_CALLBACKS = new WeakMap<object, (rect: Rect) => void>();

/**
 * The caller's `onViewportMeasure`, keyed by engine. Held here rather than handed
 * to the engine, which has no such option.
 */
const VIEWPORT_MEASURE_LISTENERS = new WeakMap<object, () => void>();

function observeElementRectWithHandle(
  instance: ElementEngine,
  callback: (rect: Rect) => void
) {
  const measured = (rect: Rect) => {
    VIEWPORT_MEASURE_LISTENERS.get(instance)?.();
    callback(rect);
  };
  RECT_CALLBACKS.set(instance, measured);
  return observeElementRect(instance, measured);
}

/** The caller's `alignToStart`, keyed by engine, as with the listeners above. */
const ALIGN_TO_START = new WeakMap<
  object,
  (index: number, size: number) => boolean
>();

function listenForAlignToStart(
  engine: object,
  alignToStart?: (index: number, size: number) => boolean
) {
  if (alignToStart) {
    ALIGN_TO_START.set(engine, alignToStart);
  } else {
    ALIGN_TO_START.delete(engine);
  }
}

/**
 * Routes the engine's end alignment through the caller's `alignToStart`. The
 * engine resolves a jump's alignment once and keeps re-aiming with it, so this
 * hooks the offset it re-aims with rather than the jump itself, and hands back
 * the start offset under the end alignment so each re-aim decides again with the
 * row's latest size.
 */
function installAlignToStart(engine: ElementEngine) {
  const offsetForIndex = engine.getOffsetForIndex;
  engine.getOffsetForIndex = (index, align) => {
    const result = offsetForIndex(index, align);
    if (result?.[1] !== "end") {
      return result;
    }
    const size = engine.measurementsCache[index]?.size;
    const start =
      size != null && ALIGN_TO_START.get(engine)?.(index, size)
        ? offsetForIndex(index, "start")
        : undefined;
    return start ? ([start[0], "end"] as const) : result;
  };
}

/**
 * Keeps a list resting at its start there when its rows resize. Under `anchorTo: "end"` the
 * engine keeps a list that is within `scrollEndThreshold` of its end at the end while rows
 * resize. A short list resting at its start counts as at its end too, so rows that measure
 * taller than estimated would scroll it down. A list that follows appends keeps its end.
 */
function installStartRest(engine: ElementEngine) {
  const resizeItem = engine.resizeItem;
  engine.resizeItem = (index, size) => {
    const options = engine.options;
    if (options.followOnAppend || (engine.scrollOffset ?? 0) > 0) {
      return resizeItem(index, size);
    }
    // No distance from the end is below -1, so the engine never treats the list as at its end.
    const threshold = options.scrollEndThreshold;
    options.scrollEndThreshold = -1;
    try {
      return resizeItem(index, size);
    } finally {
      options.scrollEndThreshold = threshold;
    }
  };
}

function listenForViewportMeasure(engine: object, listener?: () => void) {
  if (listener) {
    VIEWPORT_MEASURE_LISTENERS.set(engine, listener);
  } else {
    VIEWPORT_MEASURE_LISTENERS.delete(engine);
  }
}

/**
 * The engine's scroll-offset callbacks, keyed by engine.
 *
 * Held for the same reason as the viewport callbacks: the engine learns the
 * offset only from a real `scroll` event, which the browser delivers
 * asynchronously even for a programmatic scroll. Holding the callback lets a
 * caller state the new offset directly instead of counterfeiting a DOM event —
 * which would reach the engine flagged as user scrolling and latch its
 * `isScrolling` for the reset delay, suppressing synchronous row measurement
 * for that whole window.
 */
const OFFSET_CALLBACKS = new WeakMap<
  object,
  (offset: number, isScrolling: boolean) => void
>();

function observeElementOffsetWithHandle(
  instance: ElementEngine,
  callback: (offset: number, isScrolling: boolean) => void
) {
  OFFSET_CALLBACKS.set(instance, callback);
  return observeElementOffset(instance, callback);
}

/**
 * Tell the engine the viewport's current scroll offset, without pretending a
 * user scrolled. A no-op before the engine has mounted or once it has torn down.
 */
export function pushScrollOffset(virtualizer: {
  scrollElement?: HTMLElement | null;
}) {
  const callback = OFFSET_CALLBACKS.get(virtualizer);
  const element = virtualizer?.scrollElement;

  if (!callback || !element) {
    return;
  }

  callback(element.scrollTop, false);
}

/**
 * Re-reads the viewport and pushes the measurement into the engine, which republishes its
 * window from it. A no-op before the engine has mounted or once it has torn down.
 *
 * Measured the way the engine measures it — `offsetWidth`/`offsetHeight`, rounded — so a
 * pushed rect and an observed one are the same value and cannot disagree.
 */
export function remeasureViewport(virtualizer: {
  scrollElement?: HTMLElement | null;
}) {
  const callback = RECT_CALLBACKS.get(virtualizer);
  const element = virtualizer?.scrollElement;

  if (!callback || !element) {
    return;
  }

  callback({
    width: Math.round(element.offsetWidth),
    height: Math.round(element.offsetHeight),
  });
}

/**
 * The element-adapter plumbing every element-backed virtualizer needs.
 * `scrollToFn` and the two element observers are required with no engine
 * default, and `setOptions` replaces the whole options object rather than
 * merging into the previous one — so they must be re-supplied on every update,
 * not just at construction. Dropping them leaves the engine unable to scroll
 * (`scrollToFn is not a function`) the moment anything asks it to move, which
 * includes prepend anchoring and every `scrollTo*` API call.
 */
/**
 * Engines currently measuring from inside a ResizeObserver delivery. The engine passes the
 * observer entry only on that path; a measurement taken on mount passes none.
 */
const RESIZE_DELIVERIES = new WeakSet<object>();

function measureElementTrackingDelivery(
  element: HTMLElement,
  entry: ResizeObserverEntry | undefined,
  instance: ElementEngine
) {
  if (entry && !RESIZE_DELIVERIES.has(instance)) {
    RESIZE_DELIVERIES.add(instance);
    // One delivery measures every entry synchronously, so it ends with the current task.
    queueMicrotask(() => RESIZE_DELIVERIES.delete(instance));
  }
  return measureElement(element, entry, instance);
}

/**
 * Whether `virtualizer` is applying a size the browser just reported through a
 * ResizeObserver. A change raised then must not mount new rows in the same delivery.
 */
export function isDeliveringResize(virtualizer: object | null): boolean {
  return !!virtualizer && RESIZE_DELIVERIES.has(virtualizer);
}

const ELEMENT_ADAPTER = {
  scrollToFn: elementScroll,
  observeElementRect: observeElementRectWithHandle,
  observeElementOffset: observeElementOffsetWithHandle,
  measureElement: measureElementTrackingDelivery,
} satisfies Partial<
  ConstructorParameters<typeof Virtualizer<HTMLElement, HTMLElement>>[0]
>;

/**
 * A `rangeExtractor` extended with consumer-selected, otherwise-out-of-window
 * indices.
 *
 * Full-set deduplication is unconditional at this library wall because the engine
 * publishes one measurement per index with zero deduplication of its own. A
 * surviving duplicate becomes a duplicate `{{#each}}` key and a hard Glimmer
 * assertion.
 *
 * Ascending order is load-bearing, not cosmetic: `DVirtualList` positions rows by
 * absolute `translateY`, so appended extras would paint in the visually correct
 * spot while leaving the DOM sequence non-monotonic. DOM order === visual order;
 * `aria-posinset` order, screen-reader browse order, and the roving-focus NodeList
 * all depend on it.
 *
 * The callback is contained here because this is the one consumer callback the
 * engine invokes from inside its own memoized computation. Letting it throw
 * would leave that memo holding committed dependencies with no result, so every
 * later call short-circuits to `undefined` and the render crashes on it from
 * then on. Degrading to the unextended window keeps the list alive instead.
 *
 * Recovery is NOT automatic: the degraded result is a successful one as far as
 * the engine is concerned, so it is cached against the extractor identity and
 * the range. A callback that merely stops throwing is not consulted again until
 * one of those changes — which, for a consumer following the documented
 * reactivity contract, happens on the next input change.
 *
 * @param keepMounted - Returns extra indices to keep mounted.
 * @param leading - Number of leading indices always kept mounted, even if `keepMounted` throws.
 */
export function rangeExtractorKeepingMounted(
  keepMounted:
    | ((
        indices: readonly number[],
        range: VirtualRange
      ) => readonly number[] | null | undefined)
    | undefined,
  leading = 0
): (range: VirtualRange) => number[] {
  return (range) => {
    const indices = defaultRangeExtractor(range);
    const merged = new Set(indices);

    let extra: readonly number[];
    try {
      extra = keepMounted?.(indices, range) ?? [];
    } catch (e) {
      // eslint-disable-next-line no-console
      console.error("[d-virtual-list] keepMounted threw: ", e);
      extra = [];
    }

    for (let index = 0; index < Math.min(leading, range.count); index++) {
      merged.add(index);
    }

    for (const index of extra) {
      if (Number.isInteger(index) && index >= 0 && index < range.count) {
        merged.add(index);
      }
    }

    return [...merged].sort((a, b) => a - b);
  };
}

/**
 * Construct an element-backed virtualizer, filling in the element-observer
 * plumbing the caller does not supply. See {@link ELEMENT_ADAPTER}.
 *
 * Returned as the narrow {@link VirtualizerApi}: the engine instance has to
 * satisfy it here, which is what lets callers use it without a cast.
 */
export function createElementVirtualizer(
  options: VirtualizerOptions
): VirtualizerApi {
  const { onViewportMeasure, alignToStart, ...engineOptions } = options;
  const engine = new Virtualizer<HTMLElement, HTMLElement>({
    ...ELEMENT_ADAPTER,
    ...engineOptions,
  });
  listenForViewportMeasure(engine, onViewportMeasure);
  listenForAlignToStart(engine, alignToStart);
  installAlignToStart(engine);
  installStartRest(engine);
  return engine;
}

/**
 * Re-sync options on an existing element virtualizer, preserving the adapter
 * plumbing. Always use this instead of calling `setOptions` directly.
 *
 * Takes the narrow {@link VirtualizerApi} so the engine type does not leak to
 * callers. Every one was made by {@link createElementVirtualizer}, so the cast
 * back to the engine is the only place that crossing happens.
 */
export function updateElementVirtualizer(
  virtualizer: VirtualizerApi,
  options: VirtualizerOptions
): void {
  const { onViewportMeasure, alignToStart, ...engineOptions } = options;
  listenForViewportMeasure(virtualizer, onViewportMeasure);
  listenForAlignToStart(virtualizer, alignToStart);
  (virtualizer as ElementEngine).setOptions({
    ...ELEMENT_ADAPTER,
    ...engineOptions,
  });
}
