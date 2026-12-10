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
 */
export default class PopupWidth {
  /** Installs on the popup panel: marks it and applies the remembered width. */
  registerPanel = modifier((panel: HTMLElement) => {
    if (this.#init.isModal()) {
      return;
    }
    this.#panel = panel;
    panel.classList.add("--fits-options");
    this.#apply();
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
    if (this.#capped || this.#init.isModal()) {
      return;
    }
    this.#rows ??= row.parentElement;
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

  /** Whether the ceiling stopped the panel short of its rows, which then wrap. */
  #capped = false;

  constructor(init: PopupWidthInit) {
    this.#init = init;
  }

  #measure(entries: ResizeObserverEntry[]): void {
    let widest = this.#rowWidth;
    for (const entry of entries) {
      widest = Math.max(widest, entry.borderBoxSize[0]?.inlineSize ?? 0);
    }
    if (this.#capped || widest <= this.#rowWidth + 1) {
      return;
    }
    this.#rowWidth = widest;
    // Written in the next frame: raising the floor resizes the elements this observer watches,
    // and a write during its delivery would raise a ResizeObserver loop error.
    if (this.#frame) {
      return;
    }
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
    // The panel's borders, list margins and scrollbar sit outside the rows.
    const target = Math.ceil(
      this.#rowWidth + panel.offsetWidth - rows.clientWidth
    );
    if (target <= this.#grown + 1) {
      return;
    }
    this.#grown = target;
    this.#apply();
    // The ceiling includes the popup's border, so the room inside it can be short of the target.
    const room = panel.parentElement?.clientWidth ?? target;
    if (target > room) {
      // The rows wrap from now on, and the floor keeps to the room.
      this.#capped = true;
      this.#grown = room;
      this.#apply();
    }
  }

  #apply(): void {
    const panel = this.#panel;
    if (!panel) {
      return;
    }
    if (this.#grown) {
      panel.style.setProperty("--d-select-grown-width", `${this.#grown}px`);
    }
    panel.classList.toggle("--width-capped", this.#capped);
  }
}
