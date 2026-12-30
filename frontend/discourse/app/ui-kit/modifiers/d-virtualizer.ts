import { DEBUG } from "@glimmer/env";
import { assert } from "@ember/debug";
import { isDestroying, registerDestructor } from "@ember/destroyable";
import type Owner from "@ember/owner";
import { cancel, join, schedule } from "@ember/runloop";
import { buildWaiter } from "@ember/test-waiters";
import Modifier, { type ArgsFor } from "ember-modifier";
import { prefersReducedMotion } from "discourse/lib/utilities";
import {
  createElementVirtualizer,
  isDeliveringResize,
  isVirtualizationEnabled,
  keyFor,
  pushScrollOffset,
  rangeExtractorKeepingMounted,
  remeasureViewport,
  updateElementVirtualizer,
  type VirtualItem,
  type VirtualizerApi,
  type VirtualizerOptions,
  type VirtualKey,
  type VirtualRange,
  type VisibleRange,
} from "discourse/ui-kit/-internals/windowing/virtualizer";
import type { DVirtualListApi } from "discourse/ui-kit/d-virtual-list";

/**
 * How close (in rows) the visible range must come to an edge before its reach
 * callback arms. A few rows of lead time lets a fetch land before the reader
 * reaches the true edge.
 */
const DEFAULT_EDGE_THRESHOLD = 8;

/**
 * Once an edge has fired, the range must retreat this many rows PAST the band
 * before the edge re-arms. Without the gap, a range hovering on the band
 * boundary would re-fire on every jitter.
 */
const EDGE_HYSTERESIS = 4;

/**
 * The engine's own tolerance for treating a computed offset and the element's
 * snapped `scrollTop` as the same position. Its offsets come from arithmetic over
 * estimates and alignment halving, while `scrollTop` is snapped to the browser's
 * layout grid, so exact equality is the wrong comparison and would leave the two
 * permanently "disagreeing" for a fractional row size.
 */
const SCROLL_EPSILON = 1.5;

/**
 * The custom property a consumer sets for the gap before the first row and after
 * the last.
 */
const PADDING_TOKEN = "--d-virtual-list-padding-block";

let paddingTokenRegistered = false;

/**
 * Registers the token as a `<length>`, so computed style returns it in pixels
 * whatever unit a consumer sets it in. A second registration of the same name
 * throws, so it runs once per document.
 */
function registerPaddingToken() {
  if (paddingTokenRegistered) {
    return;
  }
  paddingTokenRegistered = true;
  try {
    CSS.registerProperty({
      name: PADDING_TOKEN,
      syntax: "<length>",
      inherits: true,
      initialValue: "0px",
    });
  } catch (e) {
    // Something else on the page registered the name first.
    if (!(e instanceof DOMException && e.name === "InvalidModificationError")) {
      throw e;
    }
  }
}

type KeepMounted = (
  indices: readonly number[],
  range: VirtualRange
) => readonly number[];

/** The visible range plus the total item count, handed to an edge callback. */
interface EdgeInfo extends VisibleRange {
  count: number;
}

interface PublishedState {
  /**
   * The rendered window. Frozen, and a copy of the engine's own array rather than
   * the array itself, so a consumer cannot write into the memoized result the
   * engine hands back on every later read. Only the array is frozen: the items in
   * it are reconstructed per computation, so a write to one cannot outlive the
   * next window change.
   */
  virtualItems: readonly VirtualItem[];
  totalSize: number;
  range: VisibleRange | null;
  /** The gap before the first row, in pixels. Every row's `start` includes it. */
  paddingStart: number;
}

interface StateSignature {
  totalSize: number;
  startIndex: number | undefined;
  endIndex: number | undefined;
  virtualItems: Array<
    readonly [VirtualKey, number, number, number, number, number]
  >;
}

interface DVirtualizerSignature<T> {
  Element: HTMLDivElement;
  Args: {
    Named: {
      /** The complete list whose visible window is rendered. */
      items: readonly T[];

      /** Returns the estimated pixel size of an unmeasured item. */
      estimateSize: (item: T, index: number) => number;

      /**
       * Field name whose value is the row's STABLE key (see {@link keyFor}). Without
       * it rows key by object identity, so a consumer that rebuilds its item objects
       * each render (fresh objects, same logical rows) orphans every measurement and
       * remounts the whole window. The field must be present and unique per row;
       * nullish/primitive rows fall back to identity keying.
       */
      key?: string;

      /** The number of extra items rendered outside the visible range. */
      overscan?: number;

      /**
       * The edge the list rests at. `"bottom"` additionally makes the engine
       * follow appends while the reader is within `scrollEndThreshold` of the
       * end; the initial rest position is applied by the component, not here.
       */
      anchor?: "top" | "bottom";

      /**
       * Distance from the end, in px, that still counts as "at the end". Governs
       * both the follow-on-append gate and the engine's at-end row-resize branch.
       * Defaults to the engine's own value, which is 1px.
       */
      scrollEndThreshold?: number;

      /**
       * Extends the default window with extra absolute indices to keep mounted.
       * Invalid and duplicate extras are discarded, and the result stays in
       * ascending index order. See {@link rangeExtractorKeepingMounted}.
       */
      keepMounted?: KeepMounted;

      /** Number of leading rows kept mounted and sticky at the top. */
      stickyCount?: number;

      /** Receives newly published virtualizer state. */
      onState?: (state: PublishedState) => void;

      /**
       * Receives the imperative virtual-list API after initialization.
       *
       * Delivered synchronously during the first `modify()`, unlike the other
       * callbacks here, which are delivered from the after-render flush. The
       * phase is load-bearing: a consumer that positions the list and then calls
       * back into the API needs the handle before that positioning runs. The
       * cost is that writing tracked state already consumed in this render pass
       * will trip a backtracking assertion — do that work in a later phase.
       */
      onRegisterApi?: (api: DVirtualListApi) => void;

      /** Runs when the visible item range changes. */
      onVisibleRangeChange?: (range: VisibleRange) => void;

      /**
       * Runs once when the visible range enters the START band (within
       * `edgeThreshold` rows of index 0), re-arming only after it retreats past
       * the band plus hysteresis. Mount at the start is suppressed (the start
       * latch begins satisfied) so a list that opens at the top does not fire.
       */
      onReachStart?: (info: EdgeInfo) => void;

      /**
       * Runs once when the visible range enters the END band (within
       * `edgeThreshold` rows of the last index), re-arming after retreat past
       * hysteresis. Unlike the start edge, the end latch begins UNsatisfied, so
       * a list whose first page already reaches the end fires on mount.
       */
      onReachEnd?: (info: EdgeInfo) => void;

      /** Rows from an edge at which its reach callback arms (default 8). */
      edgeThreshold?: number;
    };
    Positional: [];
  };
}

/**
 * Bridges the windowing engine to Glimmer's reactivity.
 *
 * Applied to the scroll element by `DVirtualList`. It owns the imperative
 * virtualizer instance and is the single reactive site for it:
 *
 * - `modify()` re-runs whenever its tracked named args change. On the first run
 *   it constructs and mounts the virtualizer; on later runs it calls
 *   `setOptions`.
 * - Engine changes enqueue one `schedule("afterRender")` flush. The flush only
 *   publishes when the total, range, or any virtual item field changes, avoiding
 *   the render loop caused by assigning an equivalent fresh array to tracked
 *   state.
 * - Teardown calls the cleanup returned by `_didMount()` and cancels any pending
 *   flush; every path that could write is fenced by destruction state.
 */
/** Keeps `settled()` waiting for an engine change deferred to the next frame. */
const FRAME_FLUSH_WAITER = buildWaiter("d-virtualizer:frame-flush");

export default class DVirtualizer<T> extends Modifier<
  DVirtualizerSignature<T>
> {
  #cleanup: (() => void) | null = null;
  #element: HTMLDivElement | null = null;
  #flushScheduled = false;
  #flushTimer: ReturnType<typeof schedule> | null = null;
  #frameFlush: { handle: number; token: unknown } | null = null;
  #getItemKey: ((index: number) => VirtualKey) | null = null;
  #getItemKeyEstimate: ((item: T, index: number) => number) | null = null;
  #getItemKeyField: string | undefined;
  #getItemKeyItems: readonly T[] | null = null;
  #lastSignature: StateSignature | null = null;
  #lastEmittedRange: VisibleRange | null = null;

  /**
   * A copy of the named args from the last `modify()`. The args object is live, so deferred
   * work that read it would run the caller's expressions again, even during teardown. The
   * copy consumes every arg, so any change runs `modify()` again and refreshes it.
   */
  #named: DVirtualizerSignature<T>["Args"]["Named"] | null = null;
  #padding = 0;

  /**
   * Rows handed to `measureElement`, measured by the next flush. A row inserted in the render
   * that changes `@items` arrives before this modifier hands the engine the new list, so
   * measuring it at once would file its size under the key the previous list had at its index.
   */
  #pendingMeasure = new Set<HTMLElement>();

  /**
   * Set when the gap changed while the list rested at its end. A scroll command
   * issued before the next flush replaces it.
   */
  #returnToEnd = false;

  /**
   * Set while the viewport's measurement applies a new gap, so the change the engine
   * reports right after it waits for the next frame too.
   */
  #gapChanging = false;

  /**
   * The row a `scrollToIndex` without an alignment is revealing. Only that reveal
   * shows a row that doesn't fit from its start.
   */
  #revealIndex: number | null = null;

  #stickyHeight = 0;
  #virtualizer: VirtualizerApi | null = null;
  #warnedZeroHeight = false;

  /**
   * The start latch begins satisfied (mount at the top is not a "reached start"
   * event); the end latch begins unsatisfied so a list whose first page already
   * fills to the end fires its end callback on mount. `count === 0` resets both.
   */
  #startLatched = true;
  #endLatched = false;

  /**
   * True while an edge callback is running. `armEdge` is inert then: the callback
   * would be clearing the latch this evaluation has just set, and the flush it
   * schedules would fire the same callback again, with no yield in between.
   */
  #inEdgeCallback = false;

  /**
   * The edge keys the latches were last evaluated against. A latch can only be
   * re-armed by a range retreat, which an `@items` change never produces: rows
   * arriving beyond the viewport move the BAND, not the range. Watching the keys
   * instead re-arms the edge the change actually touched. Null until the first
   * non-empty evaluation seeds them, which is what keeps mount suppression
   * intact across the initial transition from zero to a populated list.
   */
  #lastFirstKey: VirtualKey | null = null;
  #lastLastKey: VirtualKey | null = null;

  /**
   * The item count the edges were last evaluated against. A latch may only be
   * re-armed by a list that actually changed length, so that an in-place refresh
   * cannot be mistaken for rows arriving at an edge.
   */
  #lastCount = 0;

  /** Reentrancy guard for the synchronous offset push (see `#syncScrollOffset`). */
  #syncingScroll = false;

  /**
   * Snapshotted from the named arg in `modify()` (not read live at flush time)
   * so that CHANGING it re-invokes `modify()` — which schedules a flush that
   * re-arms the latches against the new band. Reading it only inside `#flush`
   * would leave a threshold change without a flush, so the latches would never
   * re-arm until the next unrelated scroll.
   */
  #edgeThreshold = DEFAULT_EDGE_THRESHOLD;

  constructor(owner: Owner, args: ArgsFor<DVirtualizerSignature<T>>) {
    super(owner, args);
    registerDestructor(this, () => this.#teardown());
  }

  modify(
    element: HTMLDivElement,
    _positional: [],
    named: DVirtualizerSignature<T>["Args"]["Named"]
  ) {
    this.#element = element;
    this.#named = { ...named };

    // When virtualization is globally disabled (the test render-all fallback), the
    // modifier is fully inert: the component renders every row in normal flow, so there
    // is no window to drive. Building the engine anyway would still fire edge/range
    // callbacks off a zero-height container — e.g. trip onReachEnd on mount — driving a
    // consumer's edge fetch against a list that is fully mounted. Tear down any engine a
    // prior enabled run built, so "disabled ⇒ no live virtualizer" holds and a stale
    // engine cannot keep scheduling flushes after the flag flips (a fresh mount has none).
    if (!isVirtualizationEnabled()) {
      if (this.#virtualizer) {
        this.#teardown();
      }
      return;
    }

    // A non-finite threshold makes every band comparison false, and a negative one
    // puts the band out of reach, so the edge would silently never fire again.
    const threshold = named.edgeThreshold;
    this.#edgeThreshold = Number.isFinite(threshold)
      ? Math.max(0, Math.floor(threshold!))
      : DEFAULT_EDGE_THRESHOLD;

    if (!this.#virtualizer) {
      this.#installPadding(element);
    }

    const options = this.#buildOptions(named);

    if (!this.#virtualizer) {
      // Build into locals and only adopt once mounting has fully succeeded.
      //
      // `_willUpdate()` is not inert on a first run: it attaches the observers,
      // and the rect observer reports eagerly, which measures every index through
      // the consumer's `estimateSize`. If that throws mid-way while `#virtualizer`
      // is already assigned, every later `modify()` takes the update branch and
      // the API is never registered — so `measureRow` stays a no-op and NO row is
      // ever measured, silently, for the life of the list.
      const virtualizer = createElementVirtualizer(options);

      let cleanup: (() => void) | null = null;
      try {
        cleanup = virtualizer._didMount();
        virtualizer._willUpdate();
      } catch (e) {
        cleanup?.();
        throw e;
      }

      this.#virtualizer = virtualizer;
      this.#cleanup = cleanup;
      named.onRegisterApi?.(this.#buildApi());
    } else {
      updateElementVirtualizer(this.#virtualizer, options);
      this.#growSizerToTotal();
      this.#virtualizer._willUpdate();
      this.#resyncScrollOffset();
    }

    this.#scheduleFlush();
  }

  /**
   * Locks the scroller's block padding at zero and reads the token that replaces
   * it.
   *
   * Stylesheet padding here would throw off the scroll height and leave a band
   * above pinned rows. Only an inline `!important` outranks a theme's own
   * `!important`.
   *
   * @param element - The scroll viewport.
   */
  #installPadding(element: HTMLDivElement) {
    registerPaddingToken();
    element.style.setProperty("padding-block", "0", "important");
    this.#padding = this.#readPadding(element);
    this.#writeScrollPaddingEnd(element);
  }

  /**
   * Reads the token. This costs a style read, so call it only on install and when
   * the viewport is measured, never per scroll step.
   *
   * It reads the sizer, where the stylesheet applies the token without
   * windowing. The sizer carries the consumer's `class` and `style` and inherits
   * from the viewport and its ancestors, so both modes see the same value.
   *
   * @param element - The scroll viewport.
   * @returns The gap in pixels. A negative length reads as 0.
   */
  #readPadding(element: HTMLDivElement): number {
    const value = parseFloat(
      getComputedStyle(this.#sizer() ?? element).getPropertyValue(PADDING_TOKEN)
    );
    return Number.isFinite(value) ? Math.max(0, value) : 0;
  }

  /**
   * Re-reads the token when the viewport is measured. A media or container query
   * can change it along with the viewport's size.
   */
  #syncPadding() {
    const element = this.#element;
    const virtualizer = this.#virtualizer;
    // Skips the measurement taken while mounting, which `#installPadding` covers.
    if (!element || !virtualizer || !this.#named || isDestroying(this)) {
      return;
    }
    const padding = this.#readPadding(element);
    if (padding === this.#padding) {
      return;
    }
    // The new gap changes the total but not `scrollTop`, which would leave a list
    // resting at its end short of it, and a bottom-anchored one no longer
    // following appends. The flush returns it once the sizer has the new height.
    this.#returnToEnd ||= this.#restsAtEnd(virtualizer, element);
    this.#padding = padding;
    this.#writeScrollPaddingEnd(element);
    updateElementVirtualizer(virtualizer, this.#buildOptions(this.#named));
    // This runs inside the viewport's ResizeObserver delivery. Resizing the sizer
    // there can resize the viewport too, such as by adding a scrollbar, which the
    // browser cannot deliver in the same frame.
    this.#scheduleFrameFlush();
    this.#gapChanging = true;
    queueMicrotask(() => (this.#gapChanging = false));
  }

  /**
   * Whether the list rests at its end, judged before a new gap applies.
   *
   * @param virtualizer - The engine, which has not yet seen the new viewport size.
   * @param element - The scroll viewport.
   * @returns True for a list that should return to its end.
   */
  #restsAtEnd(virtualizer: VirtualizerApi, element: HTMLDivElement): boolean {
    const viewport = virtualizer.scrollRect?.height ?? element.clientHeight;
    const total = virtualizer.getTotalSize();
    // A list that fits rests at both ends, and only a bottom-anchored one belongs
    // at the end.
    if (total <= viewport) {
      return this.#named?.anchor === "bottom";
    }
    // The live DOM already shows the resize: a grown viewport has clamped
    // `scrollTop` and can hold the whole old sizer. The engine still holds the
    // viewport size and offset the reader saw, since it hears of the new size only
    // after this runs, and of a clamped scroll only at the next scroll event.
    const offset = virtualizer.scrollOffset ?? element.scrollTop;
    return total - viewport - offset <= virtualizer.options.scrollEndThreshold;
  }

  /**
   * Whether the row being revealed shows from its start. Aligning a row taller than
   * the viewport less the gap below it by its end would hide its start, so it goes
   * one gap below any pinned rows instead, as the keyboard cursor's reveal does.
   *
   * @param index - The row the engine would align by its end.
   * @param size - The row's latest measured height.
   * @returns True to align the row by its start.
   */
  #alignToStart(index: number, size: number): boolean {
    if (index !== this.#revealIndex) {
      return false;
    }
    const viewport =
      this.#virtualizer?.scrollRect?.height ?? this.#element?.clientHeight ?? 0;
    return size > viewport - this.#padding;
  }

  /**
   * The keyboard cursor's reveal reads the scroller's CSS scroll padding, so this
   * keeps the gap below a revealed row. It is written only for a nonzero gap, so a
   * list without the token keeps a consumer's own value.
   *
   * @param element - The scroll viewport.
   */
  #writeScrollPaddingEnd(element: HTMLDivElement) {
    if (this.#padding) {
      element.style.scrollPaddingBottom = `${this.#padding}px`;
    } else {
      element.style.removeProperty("scroll-padding-bottom");
    }
  }

  /** The element whose height stands in for the whole list. */
  #sizer() {
    return (
      this.#element?.querySelector<HTMLElement>(
        ":scope > .d-virtual-list__sizer"
      ) ?? null
    );
  }

  /**
   * Sets the sizer to the engine's current total, so the scrollbar spans the whole
   * list while only a window is mounted.
   *
   * This modifier is the ONLY writer of that height. Sharing it with the component
   * would not merely be untidy: Glimmer installs a parent's modifier update before
   * its children's, so a height the component derived from tracked state would land
   * after this one and carry the PREVIOUS flush's total — reverting the raise below
   * within the same commit, and leaving the engine to reconcile a scroll target it
   * captured against a height that no longer exists.
   *
   * An empty list gets no height at all: the `empty` block renders inside this
   * element, and a self-centering empty state would collapse into a zero-height box.
   *
   * It also writes the gap as padding, a zero gap included, so the box follows the
   * gap the engine was last given rather than the stylesheet's live token.
   * Absolutely placed rows ignore the padding, since their offset includes the
   * gap. Pinned rows stay in normal flow, so the start padding moves them below
   * it. The end padding stays 0: the height already holds that gap, and padding
   * there would end the box pinned rows stick within before the list ends.
   *
   * @param options - `grow` raises the height but never lowers it.
   * @returns Whether the height went up.
   */
  #applySizerHeight({ grow = false } = {}): boolean {
    const sizer = this.#sizer();
    if (!sizer || !this.#virtualizer) {
      return false;
    }

    if (!(this.#named?.items.length ?? 0)) {
      sizer.style.removeProperty("height");
      sizer.style.removeProperty("padding-block");
      return false;
    }

    sizer.style.paddingBlock = `${this.#padding}px 0`;

    const total = this.#virtualizer.getTotalSize();
    if (grow && total <= sizer.offsetHeight) {
      return false;
    }

    const previous = parseFloat(sizer.style.height) || 0;
    sizer.style.height = `${total}px`;
    return total > previous;
  }

  /**
   * Raise the sizer to the engine's new total BEFORE the engine acts on the options
   * it was just given.
   *
   * `setOptions` resolves the keyed scroll anchor and stashes it; `_willUpdate` then
   * writes that offset to the element. At this instant the element is still as tall
   * as the OLD list, and the browser clamps a scroll past the end of it — so a
   * prepend larger than the reader's remaining distance to the bottom lands short,
   * losing the very anchor that exists to hold their position.
   *
   * Raise only. Lowering here would clamp in the other direction while the engine
   * is still deciding where to go; the flush sets the exact height afterwards.
   */
  #growSizerToTotal() {
    this.#applySizerHeight({ grow: true });
  }

  /**
   * After an `@items` change the engine can hold a scroll offset the element no
   * longer has: shrinking the sizer makes the browser clamp `scrollTop`, but that
   * clamp does not reach the engine's offset observer, so it keeps computing the
   * window from a stale, now out-of-range offset. On its own that only mis-scrolls
   * the window; combined with kept-mounted indices it surfaces as a visible gap — the
   * kept-mounted row renders at its true offset while the window sits far below it, and
   * the rows between are absent. Adopt the element's real `scrollTop` whenever the
   * two disagree so the window tracks the actual position.
   *
   * Compared with a tolerance rather than exactly, because the engine's offset is
   * arithmetic over estimates while `scrollTop` is snapped to the layout grid. A
   * no-op when they already agree, which is the common case now that
   * `#growSizerToTotal` keeps a grown list's anchored scroll reachable.
   */
  #resyncScrollOffset() {
    const element = this.#element;
    if (this.#syncingScroll || !element?.isConnected || isDestroying(this)) {
      return;
    }
    const virtualizer = this.#virtualizer;
    const engineOffset = virtualizer?.scrollOffset ?? null;
    if (
      !virtualizer ||
      engineOffset === null ||
      Math.abs(engineOffset - element.scrollTop) < SCROLL_EPSILON
    ) {
      return;
    }

    // Only correct an offset that is genuinely out of range. A mere disagreement
    // is normal mid-update — the engine may have just issued a programmatic scroll
    // whose target it has not observed yet — and adopting the element's position
    // there would overwrite that intent and settle the window somewhere stale.
    //
    // Measured against the ENGINE's new total rather than the element's height,
    // which may still describe the outgoing list during the update-time call.
    // The flush calls again after settling the height so a shrink's forced layout
    // exposes the browser-clamped position before the window is read.
    const maxOffset = Math.max(
      virtualizer.getTotalSize() - element.clientHeight,
      0
    );
    if (engineOffset <= maxOffset + SCROLL_EPSILON) {
      return;
    }

    this.#syncingScroll = true;
    try {
      pushScrollOffset(virtualizer);
    } finally {
      this.#syncingScroll = false;
    }
  }

  /**
   * Strip an animated scroll when the reader has asked for reduced motion, so a
   * consumer does not have to check for it at every call site.
   *
   * @param options - The caller's scroll options.
   * @returns The options, with any animation removed if motion is unwelcome.
   */
  #respectMotionPreference<O extends { behavior?: ScrollBehavior }>(
    options: O | undefined
  ): O | undefined {
    if (options?.behavior === "smooth" && prefersReducedMotion()) {
      return { ...options, behavior: "auto" };
    }
    return options;
  }

  #buildApi(): DVirtualListApi {
    const isScrolling = () => this.#virtualizer?.isScrolling ?? false;

    return {
      scrollToIndex: (index, options) =>
        this.#scroll(
          (virtualizer) =>
            virtualizer.scrollToIndex(
              index,
              this.#respectMotionPreference(options)
            ),
          (options?.align ?? "auto") === "auto" ? index : null
        ),
      scrollToOffset: (offset, options) =>
        this.#scroll((virtualizer) =>
          virtualizer.scrollToOffset(
            offset,
            this.#respectMotionPreference(options)
          )
        ),
      scrollToEdge: (edge) => {
        const count = this.#named?.items.length ?? 0;
        if (!count) {
          return;
        }
        this.#scroll((virtualizer) =>
          edge === "end"
            ? virtualizer.scrollToIndex(count - 1, { align: "end" })
            : virtualizer.scrollToOffset(0)
        );
      },
      armEdge: (edge) => {
        if (!this.#virtualizer || this.#inEdgeCallback || isDestroying(this)) {
          return;
        }
        if (edge === "end") {
          this.#endLatched = false;
        } else {
          this.#startLatched = false;
        }
        // Clearing the latch is all this does. The callback fires from the next
        // flush's edge evaluation, and only if the range is still in the band, so
        // a consumer cannot drive its own callback by calling this.
        this.#scheduleFlush();
      },
      measure: () => this.#virtualizer?.measure(),
      remeasureViewport: () => {
        if (this.#virtualizer) {
          remeasureViewport(this.#virtualizer);
        }
      },
      measureElement: (element) => {
        if (element instanceof HTMLElement) {
          this.#pendingMeasure.add(element);
          // Rows sit at estimated offsets until they are measured, so taller ones stick out
          // below a list sized from the estimates. Clipped, they can't make it show a
          // scrollbar that narrows them while they are measured. Off again before paint.
          this.#sizer()?.classList.add("--measuring");
          this.#scheduleFlush();
        }
      },
      visibleRange: () =>
        this.#freezeRange(this.#virtualizer?.range ?? null) ?? undefined,
      get isScrolling() {
        return isScrolling();
      },
    };
  }

  /**
   * Runs a programmatic scroll and pushes its offset into the engine at once.
   *
   * @param scroll - Scrolls the engine.
   * @param revealIndex - The row a `scrollToIndex` without an alignment reveals.
   */
  #scroll(
    scroll: (virtualizer: VirtualizerApi) => void,
    revealIndex: number | null = null
  ) {
    this.#revealIndex = revealIndex;
    this.#returnToEnd = false;
    const virtualizer = this.#virtualizer;
    if (virtualizer) {
      const before = this.#element?.scrollTop;
      scroll(virtualizer);
      this.#syncScrollOffset(before);
    }
  }

  /**
   * The engine reads the scroll offset only from the element's `scroll` event,
   * which `element.scrollTo` (used by every programmatic scroll) fires
   * ASYNCHRONOUSLY. Left to that, the window would not reflect an imperative
   * scroll until a later tick — imperceptible in a browser, but a race that
   * leaves a rendering test unsettled at the old window. Pushing the offset
   * straight into the engine makes a programmatic scroll immediately consistent;
   * the real async event that follows is a no-op (the engine short-circuits when
   * the offset already matches).
   *
   * Guarded so it only pushes when the scroll actually moved, never on a
   * detached/destroyed element, and never re-enters.
   *
   * A `behavior: "smooth"` scroll does not move `scrollTop` synchronously, so it
   * takes the no-op branch and settles through the engine's own reconcile loop
   * instead.
   *
   * @param previousScrollTop - The offset before the scroll was requested.
   */
  #syncScrollOffset(previousScrollTop: number | undefined) {
    const element = this.#element;
    if (
      this.#syncingScroll ||
      !element?.isConnected ||
      isDestroying(this) ||
      element.scrollTop === previousScrollTop
    ) {
      return;
    }
    // `scrollTop` only moves here because the engine scrolled, so it exists.
    const virtualizer = this.#virtualizer;
    assert("dVirtualizer: scroll synced without an engine", virtualizer);

    this.#syncingScroll = true;
    try {
      pushScrollOffset(virtualizer);
    } finally {
      this.#syncingScroll = false;
    }
  }

  #buildOptions(
    named: DVirtualizerSignature<T>["Args"]["Named"]
  ): VirtualizerOptions {
    const { items, estimateSize, overscan, key, keepMounted } = named;
    // Fractional and non-finite ranges can permanently poison engine memoization;
    // negative ranges leave viewport gaps.
    const normalizedOverscan =
      overscan === undefined || !Number.isFinite(overscan)
        ? 5
        : Math.max(0, Math.floor(overscan));

    if (
      !this.#getItemKey ||
      this.#getItemKeyItems !== items ||
      this.#getItemKeyField !== key ||
      this.#getItemKeyEstimate !== estimateSize
    ) {
      // Count is insufficient: a same-length replacement must key the incoming
      // items rather than keep reading the outgoing array.
      //
      // The estimate belongs in this condition even though it is not part of the
      // key. This function's identity is the only input to the engine's
      // measurement memo that we control, and the engine does not watch its own
      // `estimateSize`. Holding the function stable across an estimate change
      // therefore leaves every unmeasured row at the old size. Measured rows are
      // unaffected: the size cache is keyed by row key and survives the rebuild.
      this.#getItemKey = (index) => keyFor(items[index], key);
      this.#getItemKeyItems = items;
      this.#getItemKeyField = key;
      this.#getItemKeyEstimate = estimateSize;
    }

    const options: VirtualizerOptions = {
      // Despite the name, this does NOT set where the list rests — the component
      // applies the initial position. Unconditional because it gates key-based
      // prepend anchoring, which we always want: inserting older rows above the
      // viewport otherwise shifts everything the reader is looking at by the
      // height of what arrived. The engine's other uses of it are additionally
      // bounded by `scrollEndThreshold`.
      anchorTo: "end",
      count: items.length,
      getScrollElement: () => this.#element,
      estimateSize: (index) => estimateSize(items[index]!, index),
      getItemKey: this.#getItemKey,
      overscan: normalizedOverscan,
      // A size the browser reported is applied in the next frame (see #scheduleFrameFlush);
      // scrolling, jumps and mount measurement keep the same-render flush they rely on.
      onChange: () =>
        isDeliveringResize(this.#virtualizer) || this.#gapChanging
          ? this.#scheduleFrameFlush()
          : this.#scheduleFlush(),
      // Only a bottom-anchored list tracks the live edge. The engine gates this
      // on the reader having been within `scrollEndThreshold` of the end BEFORE
      // the append, so a reader who has scrolled up to read history is never
      // yanked down by arriving rows.
      followOnAppend: named.anchor === "bottom",
      paddingStart: this.#padding,
      paddingEnd: this.#padding,
      // A revealed row stops the gap away from the edge it scrolls to, and below
      // any pinned rows at the top, so the first and last rows show the gap.
      scrollPaddingStart: this.#stickyHeight + this.#padding,
      scrollPaddingEnd: this.#padding,
      onViewportMeasure: () => this.#syncPadding(),
      alignToStart: (index, size) => this.#alignToStart(index, size),
    };

    // Left unset the engine keeps its own 1px default. `setOptions` skips
    // undefined values, so passing it through unconditionally would be harmless
    // but would misrepresent "unset" as an explicit choice.
    if (named.scrollEndThreshold != null) {
      options.scrollEndThreshold = named.scrollEndThreshold;
    }

    // Set the extractor only when there is something to keep mounted, so the engine keeps
    // its own default path when there isn't — and so dropping `@keepMounted`
    // reverts cleanly rather than installing a pass-through.
    if (keepMounted != null || (named.stickyCount ?? 0) > 0) {
      options.rangeExtractor = rangeExtractorKeepingMounted(
        keepMounted,
        named.stickyCount
      );
    }

    return options;
  }

  #flush() {
    if (!this.#virtualizer || isDestroying(this)) {
      this.#flushScheduled = false;
      return;
    }
    // Still flagged as scheduled, so the size changes this reports join this flush.
    this.#measurePending();
    this.#flushScheduled = false;

    const count = this.#named?.items.length ?? 0;
    if (
      DEBUG &&
      count > 0 &&
      !this.#warnedZeroHeight &&
      this.#element?.clientHeight === 0
    ) {
      this.#warnedZeroHeight = true;
      // eslint-disable-next-line no-console
      console.warn(
        "[d-virtual-list] The scroll viewport has zero height; give it a height so virtualized rows can render."
      );
    }

    // Sweep disconnected rows out of the engine's ResizeObserver. A ResizeObserver
    // does not fire on removal, and the engine only self-heals opportunistically,
    // so without this the element cache grows with every row ever scrolled past.
    // The sweep contract is pinned in the virtualizer unit suite.
    this.#virtualizer.measureElement(null);

    // Settle a shrink before reading the window. Reading `scrollTop` during the
    // resync forces the browser to apply the height clamp, and pushes that
    // position into the engine before anything can be published.
    const grew = this.#applySizerHeight();
    this.#sizer()?.classList.remove("--measuring");
    this.#resyncScrollOffset();

    const returnToEnd = this.#returnToEnd;
    this.#returnToEnd = false;
    if (returnToEnd && count) {
      this.#scroll((virtualizer) =>
        virtualizer.scrollToIndex(count - 1, { align: "end" })
      );
    } else if (grew) {
      // The browser clamps a scroll the engine wrote against the old height, such
      // as keeping a growing last row at the end. A row growing into the gap
      // after it doesn't raise the scroll height, so only the new height lets
      // `_willUpdate` retry it.
      const before = this.#element?.scrollTop;
      this.#virtualizer._willUpdate();
      this.#syncScrollOffset(before);
    }

    const virtualItems = this.#virtualizer.getVirtualItems();
    const lastPinned = virtualItems.find(
      (item) =>
        item.index === Math.min(this.#named?.stickyCount ?? 0, count) - 1
    );
    // Row offsets include the gap before the list, but pinned rows stick at the
    // edge.
    const stickyHeight = lastPinned ? lastPinned.end - this.#padding : 0;
    if (stickyHeight !== this.#stickyHeight) {
      this.#stickyHeight = stickyHeight;
      // Measurement follows option construction, so publish the measured zone again.
      updateElementVirtualizer(
        this.#virtualizer,
        this.#buildOptions(this.#named!)
      );
    }
    if (this.#element) {
      this.#element.style.scrollPaddingTop = `${stickyHeight + this.#padding}px`;
    }
    const totalSize = this.#virtualizer.getTotalSize();
    const range = this.#virtualizer.range;

    const signature = this.#stateSignature(virtualItems, totalSize, range);

    // Hand out frozen copies, never the engine's own objects. `range` stays
    // attached to the engine between computations and its committed value is what
    // the engine's change memo compares against, and `getVirtualItems()` returns a
    // memoized array the engine keeps handing back — so a consumer that wrote
    // through either could silently stop the window from updating.
    const publishedRange = this.#freezeRange(range);
    const publishedItems = Object.freeze([...virtualItems]);

    // Publish BEFORE any edge callback runs. The window is what the component
    // needs to render at all, so it must not sit behind a consumer callback that
    // could throw — the engine's own change memo has already committed by the
    // time this runs, so a flush lost to an exception is never re-driven and the
    // list would stay blank for good.
    if (!this.#signaturesMatch(signature, this.#lastSignature)) {
      this.#lastSignature = signature;

      const published = this.#safely("onState", () =>
        this.#named?.onState?.({
          virtualItems: publishedItems,
          totalSize,
          range: publishedRange,
          paddingStart: this.#padding,
        })
      );

      // Drop the memo when the publish did not happen. Unlike the edge callbacks,
      // this one carries the window the component renders from, so remembering a
      // publish that threw would match forever and strand the list on whatever it
      // last drew — for a mounted list nobody scrolls, that is permanent.
      if (!published) {
        this.#lastSignature = null;
      }

      // A row remeasurement changes the signature (sizes/offsets shift) without
      // moving the visible indices. Gate the range callback on a real start/end
      // change so a size-only remeasure does not publish a spurious range event.
      if (range && this.#rangeIndicesChanged(range)) {
        this.#lastEmittedRange = {
          startIndex: range.startIndex,
          endIndex: range.endIndex,
        };
        this.#safely("onVisibleRangeChange", () =>
          this.#named?.onVisibleRangeChange?.(publishedRange!)
        );
      }
    }

    // Deliberately outside the signature gate: the edge inputs (range, count,
    // threshold) are not all captured by the rendering signature, so a
    // threshold-only change — which leaves the rendered window identical — must
    // still re-arm the latches.
    this.#evaluateEdges(range, count);
  }

  /**
   * Runs a callback so that throwing cannot abort the flush around it.
   *
   * A latch or cache the caller owns is committed BEFORE the call, so a callback
   * that throws every time is not retried on every subsequent flush. That trade
   * only makes sense for a callback whose loss costs the consumer an event; where
   * the loss would instead desync the rendered window, the caller must undo its
   * commit on a false return rather than memoize a publish that never happened.
   *
   * @param label - Callback name, used to attribute the error.
   * @param run - The callback to invoke.
   * @returns Whether it completed without throwing.
   */
  #safely(label: string, run: () => void): boolean {
    try {
      run();
      return true;
    } catch (e) {
      // eslint-disable-next-line no-console
      console.error(`[d-virtual-list] ${label} threw: `, e);
      return false;
    }
  }

  /**
   * Re-arms the edge whose boundary row changed identity, so a consumer that
   * answers an edge callback by growing the list can reach that edge again.
   *
   * Direction matters: an append moves the end band away from a range that has
   * not moved, so the retreat rule alone would re-arm only for a page bigger than
   * the band plus hysteresis, and a smaller page would stall the edge forever.
   * Keying off the boundary rows instead re-arms exactly the edge that gained
   * rows, which is why a tail change must not disturb the start latch.
   *
   * @param count - The total number of items, known to be non-zero.
   */
  #rearmEdgesForItemChange(count: number) {
    const named = this.#named;
    if (!named) {
      return;
    }

    const firstKey = keyFor(named.items[0], named.key);
    const lastKey = keyFor(named.items[count - 1], named.key);
    const previousCount = this.#lastCount;

    this.#lastCount = count;

    // Seed only: the first non-empty evaluation must not unlatch, or a list that
    // mounts non-empty would lose the deliberate start-edge suppression.
    if (this.#lastFirstKey === null && this.#lastLastKey === null) {
      this.#lastFirstKey = firstKey;
      this.#lastLastKey = lastKey;
      return;
    }

    const previousFirstKey = this.#lastFirstKey;
    const previousLastKey = this.#lastLastKey;
    this.#lastFirstKey = firstKey;
    this.#lastLastKey = lastKey;

    // Whether a changed boundary key means anything depends on how rows are keyed.
    //
    // With an explicit `@key` the key IS the row's logical identity, so a changed
    // boundary is a genuinely different row and re-arming is right even at a
    // constant length — which is exactly a capped stream, appending at the tail
    // while dropping from the head.
    //
    // Without one, rows key by object identity, and a consumer that rebuilds its
    // items in place hands over brand new boundary keys for the very same rows.
    // Re-arming there would answer an edge callback with an edge callback: the
    // consumer refreshes, the boundary key changes, the range is still in the
    // band, and it fires again. So an unkeyed list additionally has to have
    // changed length before a boundary is believed.
    if (!named.key && count === previousCount) {
      return;
    }

    const headChanged = firstKey !== previousFirstKey;
    const tailChanged = lastKey !== previousLastKey;

    if (!headChanged && !tailChanged && count === previousCount) {
      return;
    }

    // Neither boundary moved yet the list changed length, so rows were inserted
    // between them — which is what a list carrying a stable trailing sentinel
    // looks like, a loading skeleton or placeholder that outlives the page it
    // announces. The side cannot be told apart, so arm both rather than let an
    // edge stall forever behind a row whose key never changes.
    if (!headChanged && !tailChanged) {
      this.#startLatched = false;
      this.#endLatched = false;
      return;
    }

    if (headChanged) {
      this.#startLatched = false;
    }
    if (tailChanged) {
      this.#endLatched = false;
    }
  }

  #rangeIndicesChanged(range: VisibleRange): boolean {
    const last = this.#lastEmittedRange;
    return (
      !last ||
      last.startIndex !== range.startIndex ||
      last.endIndex !== range.endIndex
    );
  }

  /**
   * Fires `onReachStart`/`onReachEnd` once per entry into an edge band, re-arming
   * after the range retreats past the band plus hysteresis OR when the list gains
   * a new edge (see `#rearmEdgesForItemChange`). An empty list returns both
   * latches to their MOUNT state, so a refill behaves like a fresh mount: the end
   * edge can fire again and the start edge stays suppressed. A null range holds
   * the current state (nothing measured yet) but still tracks the edges.
   *
   * @param range - The visible range, or null before anything has been measured.
   * @param count - The total number of items.
   */
  #evaluateEdges(range: VisibleRange | null, count: number) {
    if (count === 0) {
      this.#startLatched = true;
      this.#endLatched = false;
      // Dropping the emitted range alongside the latches keeps an empty->refill
      // cycle from swallowing the new list's first range event when it happens to
      // land on the same indices.
      this.#lastEmittedRange = null;
      this.#lastFirstKey = null;
      this.#lastLastKey = null;
      this.#lastCount = 0;
      return;
    }

    this.#rearmEdgesForItemChange(count);

    if (!range) {
      return;
    }

    const threshold = this.#edgeThreshold;
    const startBand = threshold;
    const endBand = count - 1 - threshold;

    if (range.startIndex <= startBand) {
      if (!this.#startLatched) {
        this.#startLatched = true;
        this.#inEdgeCallback = true;
        try {
          this.#safely("onReachStart", () =>
            this.#named?.onReachStart?.({ ...range, count })
          );
        } finally {
          this.#inEdgeCallback = false;
        }
      }
    } else if (range.startIndex > startBand + EDGE_HYSTERESIS) {
      this.#startLatched = false;
    }

    if (range.endIndex >= endBand) {
      if (!this.#endLatched) {
        this.#endLatched = true;
        this.#inEdgeCallback = true;
        try {
          this.#safely("onReachEnd", () =>
            this.#named?.onReachEnd?.({ ...range, count })
          );
        } finally {
          this.#inEdgeCallback = false;
        }
      }
    } else if (range.endIndex < endBand - EDGE_HYSTERESIS) {
      this.#endLatched = false;
    }
  }

  /**
   * A frozen copy of a range. Hand these out, never the engine's own object: `range`
   * stays attached to the engine between computations, and its committed value is what
   * the engine's change memo compares against.
   */
  #freezeRange(range: VisibleRange | null): Readonly<VisibleRange> | null {
    return range
      ? Object.freeze({
          startIndex: range.startIndex,
          endIndex: range.endIndex,
        })
      : null;
  }

  /** Measures the rows queued by `measureElement`, against the list the engine now holds. */
  #measurePending() {
    const count = this.#named?.items.length ?? 0;
    for (const element of this.#pendingMeasure) {
      // The engine observes a row it cannot resolve under a key no row has, so refuse it.
      // `Number("")` is 0, so an empty `data-index` is refused before it is parsed.
      const raw = element.dataset.index;
      const index = raw?.trim() ? Number(raw) : NaN;
      if (
        element.isConnected &&
        Number.isInteger(index) &&
        index >= 0 &&
        index < count
      ) {
        this.#virtualizer?.measureElement(element);
      }
    }
    this.#pendingMeasure.clear();
  }

  #scheduleFlush() {
    if (this.#flushScheduled || isDestroying(this)) {
      return;
    }
    this.#flushScheduled = true;
    this.#flushTimer = schedule("afterRender", this, this.#flush);
  }

  /**
   * Flushes an engine-reported change in the next animation frame.
   *
   * The engine reports row resizes from inside the browser's ResizeObserver delivery. A flush
   * there can shift the window and mount new rows, whose first size notifications the browser
   * cannot deliver in the same frame, so it raises a window error. The new window lands one
   * frame later, which is the catch-up the browser would force anyway.
   */
  #scheduleFrameFlush() {
    if (this.#frameFlush || isDestroying(this)) {
      return;
    }
    const token = FRAME_FLUSH_WAITER.beginAsync();
    const handle = requestAnimationFrame(() => {
      this.#frameFlush = null;
      FRAME_FLUSH_WAITER.endAsync(token);
      if (!isDestroying(this)) {
        join(this, this.#flush);
      }
    });
    this.#frameFlush = { handle, token };
  }

  #signaturesMatch(
    current: StateSignature,
    previous: StateSignature | null
  ): boolean {
    if (
      !previous ||
      current.totalSize !== previous.totalSize ||
      current.startIndex !== previous.startIndex ||
      current.endIndex !== previous.endIndex ||
      current.virtualItems.length !== previous.virtualItems.length
    ) {
      return false;
    }

    return current.virtualItems.every((item, index) =>
      item.every(
        (value, field) => value === previous.virtualItems[index]![field]
      )
    );
  }

  #stateSignature(
    virtualItems: VirtualItem[],
    totalSize: number,
    range: VisibleRange | null
  ): StateSignature {
    return {
      totalSize,
      startIndex: range?.startIndex,
      endIndex: range?.endIndex,
      virtualItems: virtualItems.map(
        ({ key, index, start, end, size, lane }) => [
          key,
          index,
          start,
          end,
          size,
          lane,
        ]
      ),
    };
  }

  #teardown() {
    if (this.#flushTimer) {
      cancel(this.#flushTimer);
    }
    this.#flushScheduled = false;
    if (this.#frameFlush) {
      cancelAnimationFrame(this.#frameFlush.handle);
      FRAME_FLUSH_WAITER.endAsync(this.#frameFlush.token);
      this.#frameFlush = null;
    }
    this.#cleanup?.();
    this.#cleanup = null;
    this.#virtualizer = null;
    this.#pendingMeasure.clear();
    // Drop the publish and edge bookkeeping with the engine that produced it.
    // This path is not only destruction: the disabled-virtualization branch tears
    // down a live modifier, and a later re-enable builds a FRESH engine that must
    // not inherit the previous one's de-dup memo or latch state.
    this.#lastSignature = null;
    this.#lastEmittedRange = null;
    this.#lastFirstKey = null;
    this.#lastLastKey = null;
    this.#lastCount = 0;
    this.#startLatched = true;
    this.#endLatched = false;
    // Drop the element too: a retained API handle or a pending `next()` scroll
    // must not dispatch a synthetic event onto a detached node after teardown.
    this.#element = null;
  }
}
