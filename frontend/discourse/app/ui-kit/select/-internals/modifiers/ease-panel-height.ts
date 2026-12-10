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
 * select's motion. When that transition takes no time, because motion is off or reduced, a
 * change is left alone and nothing is measured.
 *
 * A change to the panel's content is checked in the next animation frame. That runs before the
 * frame is laid out and painted, so the new height is never shown before the ease starts, and
 * after a render's later passes, such as a list measuring its rows, so a passing state is never
 * eased to. A resize observer keeps the height the panel was painted at; it never changes it,
 * since resizing an observed element from its own callback is an error.
 *
 * While it eases the panel carries `--sizing`, and `--sizing-gutter` when the list will scroll
 * once settled.
 */
export default class EasePanelHeight extends Modifier<EasePanelHeightSignature> {
  #check: { frame: number; token: unknown } | null = null;
  #element: HTMLElement | null = null;
  #height = 0;
  #mutations: MutationObserver | null = null;
  #resizes: ResizeObserver | null = null;
  #sizingTo: number | null = null;

  #changed = (): void => {
    if (!this.#check && this.#sizingTo === null && this.#animates()) {
      this.#scheduleCheck();
    }
  };

  #checked = (): void => {
    this.#endCheck();
    const element = this.#element;
    if (!element || this.#sizingTo !== null) {
      return;
    }
    const height = element.offsetHeight;
    const from = this.#height;
    this.#height = height;
    // Motion may have been turned off since the change was seen.
    if (from && Math.abs(height - from) >= 1 && this.#animates()) {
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
      attributes: true,
      characterData: true,
      childList: true,
      subtree: true,
    });
    // Records the height the panel opens at.
    this.#scheduleCheck();
  }

  /** Whether the stylesheet's height transition takes any time right now. */
  #animates(): boolean {
    const { transitionDuration } = getComputedStyle(this.#element!);
    return transitionDuration.split(",").some((part) => parseFloat(part) > 0);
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

    const now = element.offsetHeight;
    this.#height = now;
    if (Math.abs(now - to) >= 1 && this.#animates()) {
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
      element.classList.remove("--sizing", "--sizing-gutter");
    }
    this.#element = null;
    this.#height = 0;
    this.#sizingTo = null;
  }
}
