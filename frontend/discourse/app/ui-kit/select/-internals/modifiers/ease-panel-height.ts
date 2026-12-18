import { registerDestructor } from "@ember/destroyable";
import type Owner from "@ember/owner";
import { buildWaiter } from "@ember/test-waiters";
import Modifier, { type ArgsFor } from "ember-modifier";

/** Holds `settled()` while a check of the panel's height waits for its frame. */
const WAITER = buildWaiter("ease-panel-height");

interface EasePanelHeightSignature {
  /** The select's panel. */
  Element: HTMLElement;
}

/**
 * Lets the stylesheet ease the panel from its old height to its new one whenever its content
 * changes: more or fewer results, or the list giving way to a message, a loading state or an
 * error. A CSS transition cannot run between two `auto` heights, so the panel is held at its old
 * height in pixels and then set to the new one, and the stylesheet's height transition on
 * `.d-select__panel` does the rest. Its duration and curve live there, with the rest of the
 * select's motion. Only a transition of `height` counts. When there is none, or it takes no time
 * because motion is off or reduced, a change is left alone and nothing is measured.
 *
 * A change to the panel's content is checked in the next animation frame, after a render's later
 * passes such as the list measuring its rows, so a passing state is never eased to. A change
 * outside the list, such as the list giving way to a message, also holds the panel at the height
 * it was painted at until then, so one made inside a frame callback is not shown at its new
 * height before the ease starts. Only nodes and text added or removed start a check, not
 * attributes or sizes, so a row that grows later, as when an image loads, resizes the panel
 * without easing. A resize observer keeps the painted height; it never changes it, since
 * resizing an observed element from its own callback is an error. Whether the panel eases is
 * read from its style once per check, not on every change.
 *
 * While it eases the panel carries `--sizing`, and `--sizing-gutter` when the list will scroll
 * once settled.
 *
 * Skeleton rows that replace results keep the height the results had, with `--holding`, so the
 * panel eases once, when the next content arrives, instead of twice.
 */
export default class EasePanelHeight extends Modifier<EasePanelHeightSignature> {
  #check: { frame: number; token: unknown } | null = null;
  #element: HTMLElement | null = null;

  /** Whether the panel has a height transition that takes time, as of the last check. */
  #eases = false;
  #height = 0;
  #mutations: MutationObserver | null = null;
  #resizes: ResizeObserver | null = null;
  #sizingTo: number | null = null;

  #changed = (records: MutationRecord[]): void => {
    if (this.#check || this.#sizingTo !== null || !this.#eases) {
      return;
    }
    // Rows swapping as the list scrolls leave the height alone, and are too frequent to hold for.
    if (records.some((record) => !this.#inList(record.target))) {
      this.#element!.style.height = `${this.#height}px`;
    }
    this.#scheduleCheck();
  };

  #checked = (): void => {
    this.#endCheck();
    const element = this.#element;
    if (!element || this.#sizingTo !== null) {
      return;
    }
    this.#eases = this.#readEases();
    element.classList.remove("--holding");
    element.style.removeProperty("height");
    const from = this.#height;
    if (from && this.#eases && this.#showsSkeleton()) {
      this.#hold(from);
      return;
    }
    const height = element.offsetHeight;
    this.#height = height;
    if (from && Math.abs(height - from) >= 1 && this.#eases) {
      this.#ease(from, height);
    }
  };

  #resized = (entries: ResizeObserverEntry[]): void => {
    // A pending check still needs the height painted before the change.
    if (this.#sizingTo === null && !this.#check) {
      // Layout pixels, so neither an ancestor's scale nor the panel's opening transform counts.
      this.#height =
        entries.at(-1)?.borderBoxSize[0]?.blockSize ?? this.#height;
    }
  };

  #settled = (event: TransitionEvent): void => {
    if (event.target === this.#element && event.propertyName === "height") {
      this.#release();
    }
  };

  /**
   * @param owner - The owner.
   * @param args - The modifier's arguments.
   */
  constructor(owner: Owner, args: ArgsFor<EasePanelHeightSignature>) {
    super(owner, args);
    registerDestructor(this, () => this.#cleanup());
  }

  /**
   * Starts watching the panel.
   *
   * @param element - The panel.
   */
  modify(element: HTMLElement): void {
    if (this.#element === element) {
      return;
    }
    this.#cleanup();
    this.#element = element;
    element.addEventListener("transitionend", this.#settled);
    element.addEventListener("transitioncancel", this.#settled);
    this.#resizes = new ResizeObserver(this.#resized);
    this.#resizes.observe(element);
    this.#mutations = new MutationObserver(this.#changed);
    this.#mutations.observe(element, {
      characterData: true,
      childList: true,
      subtree: true,
    });
    // Records the height the panel opens at.
    this.#scheduleCheck();
  }

  /** Whether a node is inside the panel's list, where rows come and go as it scrolls. */
  #inList(node: Node): boolean {
    const element = node instanceof Element ? node : node.parentElement;
    return !!element?.closest(".d-select__panel > .d-virtual-list");
  }

  /** Whether skeleton rows stand in for the panel's results. */
  #showsSkeleton(): boolean {
    return !!this.#element!.querySelector(
      ":scope > .d-select__listbox.--loading"
    );
  }

  /** Keeps the panel at a height while skeleton rows fill it. */
  #hold(height: number): void {
    this.#element!.style.height = `${height}px`;
    this.#element!.classList.add("--holding");
    this.#height = height;
  }

  /** Whether the panel's style gives `height` a transition that takes any time. */
  #readEases(): boolean {
    const style = getComputedStyle(this.#element!);
    const durations = style.transitionDuration.split(",").map(parseFloat);
    return style.transitionProperty
      .split(",")
      .some(
        (property, index) =>
          ["all", "height"].includes(property.trim()) &&
          durations[index % durations.length] > 0
      );
  }

  #scheduleCheck(): void {
    this.#check = {
      frame: requestAnimationFrame(this.#checked),
      token: WAITER.beginAsync(),
    };
  }

  #endCheck(): void {
    if (this.#check) {
      cancelAnimationFrame(this.#check.frame);
      WAITER.endAsync(this.#check.token);
      this.#check = null;
    }
  }

  #ease(from: number, to: number): void {
    const element = this.#element!;
    // Measured at the settled size, before the panel is held at the old one.
    const list = element.querySelector<HTMLElement>(":scope > .d-virtual-list");
    element.classList.add("--sizing");
    element.classList.toggle(
      "--sizing-gutter",
      !!list && list.scrollHeight > list.clientHeight + 1
    );
    this.#sizingTo = to;

    element.style.height = `${from}px`;
    // Commits the old height, so setting the new one transitions from it.
    void element.offsetHeight;
    element.style.height = `${to}px`;

    // Only a running height transition ends in the event that releases the panel. A style can
    // still give `height` none, as `transition: all 150ms, height 0s` does.
    const started = element
      .getAnimations()
      .some(
        (animation) =>
          animation instanceof CSSTransition &&
          animation.transitionProperty === "height"
      );
    if (!started) {
      this.#release();
    }
  }

  /** Lets the panel take its own height again, and eases on if the content changed meanwhile. */
  #release(): void {
    const element = this.#element;
    const to = this.#sizingTo;
    if (!element || to === null) {
      return;
    }
    this.#sizingTo = null;
    element.style.removeProperty("height");
    element.classList.remove("--sizing", "--sizing-gutter");
    // Skeleton rows that came in while it eased keep the height it eased to.
    if (this.#eases && this.#showsSkeleton()) {
      this.#hold(to);
      return;
    }

    const now = element.offsetHeight;
    this.#height = now;
    if (Math.abs(now - to) >= 1 && this.#eases) {
      this.#ease(to, now);
    }
  }

  #cleanup(): void {
    this.#resizes?.disconnect();
    this.#resizes = null;
    this.#mutations?.disconnect();
    this.#mutations = null;
    this.#endCheck();
    const element = this.#element;
    if (element) {
      element.removeEventListener("transitionend", this.#settled);
      element.removeEventListener("transitioncancel", this.#settled);
      element.style.removeProperty("height");
      element.classList.remove("--holding", "--sizing", "--sizing-gutter");
    }
    this.#element = null;
    this.#eases = false;
    this.#height = 0;
    this.#sizingTo = null;
  }
}
