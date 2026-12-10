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
  /** Installs on the popup panel: marks it, applies the remembered width and limits the rows. */
  registerPanel = modifier((panel: HTMLElement) => {
    if (this.#init.isModal()) {
      return;
    }
    this.#panel = panel;
    panel.classList.add("--fits-options");
    this.#apply();
    this.#limitRows();
    return () => {
      if (this.#frame) {
        cancelAnimationFrame(this.#frame.handle);
        WIDTH_WRITE_WAITER.endAsync(this.#frame.token);
        this.#frame = null;
      }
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

  /** The widest option row measured so far, in CSS pixels. */
  #rowWidth = 0;

  /** The widest the panel has been, kept as its floor for this open and the next ones. */
  #grown = 0;

  /** The widest a row may be, and the panel's width at the ceiling, once measured. */
  #limits: { row: number; panel: number } | null = null;

  constructor(init: PopupWidthInit) {
    this.#init = init;
  }

  /** Sets the rows' limit once both the panel and its rows are in the page. */
  #limitRows(): void {
    const panel = this.#panel;
    const rows = this.#rows;
    const content = panel?.closest<HTMLElement>(".d-select__content");
    if (!panel || !rows || !content) {
      return;
    }
    const list = rows.closest<HTMLElement>(".d-virtual-list");
    const ceiling = parseFloat(getComputedStyle(content).maxWidth);
    if (!list || Number.isNaN(ceiling)) {
      return;
    }
    // Measured with a scrollbar's room kept, so the rows don't rewrap when one appears. The list
    // doesn't keep that room itself, so the rows of a short list reach its edge.
    list.style.scrollbarGutter = "stable";
    const frame = content.offsetWidth - rows.clientWidth;
    list.style.removeProperty("scrollbar-gutter");
    this.#limits = {
      row: Math.floor(ceiling - frame),
      panel: Math.floor(ceiling - (content.offsetWidth - panel.offsetWidth)),
    };
    panel.style.setProperty(
      "--d-select-row-max-width",
      `${this.#limits.row}px`
    );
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
      this.#limits &&
      this.#rowWidth >= this.#limits.row - 1 &&
      this.#rowWidth > rows.clientWidth + 1
    ) {
      target = this.#limits.panel;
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
