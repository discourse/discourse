import { buildWaiter } from "@ember/test-waiters";
import { modifier } from "ember-modifier";

/** Keeps `settled()` waiting for a width write deferred to the next frame. */
const WIDTH_WRITE_WAITER = buildWaiter("d-select:popup-width");

/** What the popup width needs from its select. */
interface PopupWidthInit {
  /** Whether the list shows in the mobile modal, which keeps its own width. */
  isModal: () => boolean;
}

/**
 * Sizes `DSelect`'s popup to the wider of its options and its other content.
 *
 * Blocks such as the footer size the panel as usual. The windowed list positions its option rows
 * absolutely, so they give the panel no width of their own. Each row instead reports its width to
 * one ResizeObserver. A row is as wide as its content or the panel, whichever is wider, so it also
 * reports a panel that another block widened. The widest width seen becomes the panel's floor,
 * through `--d-select-grown-width`. So the popup never shrinks while the reader types or scrolls,
 * and it keeps its width when the select opens again. The stylesheet caps that floor at
 * `--d-select-menu-max-width` and keeps the trigger's width as the lowest floor.
 *
 * Rows never grow past the room a popup at its ceiling leaves them, scrollbar included, through
 * `--d-select-row-max-width`. It's set before the first paint, so a long row wraps at its final
 * width from the start.
 */
export default class PopupWidth {
  /** Installs on the popup panel: marks it, applies the remembered width and sets the limits. */
  registerPanel = modifier((panel: HTMLElement) => {
    if (this.#init.isModal()) {
      return;
    }
    this.#panel = panel;
    panel.classList.add("--fits-options");
    this.#apply();
    this.#limitPanel();
    this.#limitRows();
    // A narrower window or a lowered ceiling shrinks the popup while it's open, so the limits
    // are measured again.
    const content = panel.closest<HTMLElement>(".d-select__content");
    const ceilingObserver = new ResizeObserver(() => this.#relimit());
    if (content) {
      ceilingObserver.observe(content);
    }
    return () => {
      ceilingObserver.disconnect();
      for (const frame of [this.#frame, this.#limitFrame]) {
        if (frame) {
          cancelAnimationFrame(frame.handle);
          WIDTH_WRITE_WAITER.endAsync(frame.token);
        }
      }
      this.#frame = null;
      this.#limitFrame = null;
      this.#observer?.disconnect();
      this.#observer = null;
      this.#panel = null;
      this.#rows = null;
    };
  });

  /** Installs on each option row: reports the row's natural width. */
  observeRow = modifier((row: HTMLElement) => {
    // Rows can install before the panel does, so they don't wait for it.
    if (this.#init.isModal()) {
      return;
    }
    if (!this.#rows) {
      this.#rows = row.parentElement;
      this.#limitRows();
    }
    this.#observer ??= new ResizeObserver((entries) => this.#measure(entries));
    this.#observer.observe(row);
    return () => this.#observer?.unobserve(row);
  });

  #init: PopupWidthInit;
  #observer: ResizeObserver | null = null;
  #panel: HTMLElement | null = null;
  #rows: HTMLElement | null = null;
  #frame: { handle: number; token: unknown } | null = null;
  #limitFrame: { handle: number; token: unknown } | null = null;

  /** The widest option row measured so far, in CSS pixels. */
  #rowWidth = 0;

  /** The widest the panel has been, kept as its floor for this open and the next ones. */
  #grown = 0;

  /** The ceiling the limits were measured for, in pixels. */
  #measuredCeiling: number | null = null;

  /** The panel's width at the ceiling, once measured. */
  #panelLimit: number | null = null;

  /** The widest a row may be, once measured. */
  #rowLimit: number | null = null;

  constructor(init: PopupWidthInit) {
    this.#init = init;
  }

  /** The popup's ceiling in pixels, or null when it has none. */
  #ceiling(content: HTMLElement): number | null {
    const ceiling = parseFloat(getComputedStyle(content).maxWidth);
    return Number.isNaN(ceiling) ? null : ceiling;
  }

  /**
   * Sets the panel's width at the ceiling. The ceiling includes the popup's border, so the
   * stylesheet caps the panel's floors with this instead.
   */
  #limitPanel(): void {
    const panel = this.#panel;
    const room = panel?.parentElement;
    const content = panel?.closest<HTMLElement>(".d-select__content");
    const ceiling = content && this.#ceiling(content);
    if (!panel || !room || !content || ceiling == null) {
      return;
    }
    this.#measuredCeiling = ceiling;
    // Read from the panel's container, which stays inside the popup even when the panel doesn't.
    this.#panelLimit = Math.floor(
      ceiling - (content.offsetWidth - room.clientWidth)
    );
    panel.style.setProperty(
      "--d-select-panel-max-width",
      `${this.#panelLimit}px`
    );
  }

  /** Sets the rows' limit once both the panel and its rows are in the page. */
  #limitRows(): void {
    const panel = this.#panel;
    const rows = this.#rows;
    const content = panel?.closest<HTMLElement>(".d-select__content");
    const list = rows?.closest<HTMLElement>(".d-virtual-list");
    const ceiling = content && this.#ceiling(content);
    if (!panel || !rows || !content || !list || ceiling == null) {
      return;
    }
    // Measured with a scrollbar's room kept, so the rows don't rewrap when one appears. The list
    // doesn't keep that room itself, so the rows of a short list reach its edge.
    list.style.scrollbarGutter = "stable";
    const frame = content.offsetWidth - rows.clientWidth;
    list.style.removeProperty("scrollbar-gutter");
    this.#rowLimit = Math.floor(ceiling - frame);
    panel.style.setProperty("--d-select-row-max-width", `${this.#rowLimit}px`);
  }

  /** Measures the limits again in the next frame, as `#measure` writes, to avoid a resize loop. */
  #relimit(): void {
    if (this.#limitFrame) {
      return;
    }
    const token = WIDTH_WRITE_WAITER.beginAsync();
    const handle = requestAnimationFrame(() => {
      this.#limitFrame = null;
      WIDTH_WRITE_WAITER.endAsync(token);
      // The popup also resizes as it grows; only a moved ceiling changes the limits.
      const content = this.#panel?.closest<HTMLElement>(".d-select__content");
      if (content && this.#ceiling(content) !== this.#measuredCeiling) {
        this.#limitPanel();
        this.#limitRows();
      }
    });
    this.#limitFrame = { handle, token };
  }

  #measure(entries: ResizeObserverEntry[]): void {
    let widest = this.#rowWidth;
    for (const entry of entries) {
      widest = Math.max(widest, entry.borderBoxSize[0]?.inlineSize ?? 0);
    }
    if (widest <= this.#rowWidth + 1) {
      return;
    }
    this.#rowWidth = widest;
    if (this.#frame) {
      return;
    }
    // Written in the next frame: raising the floor resizes the rows this observer watches, and a
    // write during its delivery would raise a ResizeObserver loop error.
    const token = WIDTH_WRITE_WAITER.beginAsync();
    const handle = requestAnimationFrame(() => {
      this.#frame = null;
      WIDTH_WRITE_WAITER.endAsync(token);
      this.#grow();
    });
    this.#frame = { handle, token };
  }

  #grow(): void {
    const panel = this.#panel;
    const rows = this.#rows;
    if (!panel || !rows) {
      return;
    }
    // The panel's borders, list margins and any scrollbar sit outside the rows.
    let target = Math.ceil(
      this.#rowWidth + panel.offsetWidth - rows.clientWidth
    );
    // A row held at its limit, wider than the list it sits in, wraps. So the panel takes all the
    // room the ceiling allows. A row only stretched to fill a wide panel is never wider than it.
    if (
      this.#rowLimit != null &&
      this.#panelLimit != null &&
      this.#rowWidth >= this.#rowLimit - 1 &&
      this.#rowWidth > rows.clientWidth + 1
    ) {
      target = this.#panelLimit;
    }
    if (target <= this.#grown + 1) {
      return;
    }
    this.#grown = target;
    this.#apply();
  }

  #apply(): void {
    if (this.#panel && this.#grown) {
      this.#panel.style.setProperty(
        "--d-select-grown-width",
        `${this.#grown}px`
      );
    }
  }
}
