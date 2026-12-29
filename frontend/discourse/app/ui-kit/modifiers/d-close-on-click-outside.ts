import { registerDestructor } from "@ember/destroyable";
import type Owner from "@ember/owner";
import Modifier, { type ArgsFor } from "ember-modifier";
import { bind } from "discourse/lib/decorators";

interface DCloseOnClickOutsideOptions {
  /** Use a completed click when dismissing on press would move the clicked control. */
  event?: "pointerdown" | "click";
  /** A selector for an element that does not count as outside. Ignored when `target` is set. */
  targetSelector?: string;
  /** A selector for a second element that does not count as outside. */
  secondaryTargetSelector?: string;
  /** An element that does not count as outside. Takes precedence over `targetSelector`. */
  target?: Element | null;
}

interface DCloseOnClickOutsideSignature {
  Element: Element;
  Args: {
    Positional: [
      /** Called with the triggering event when the user presses or clicks outside. */
      closeFn: (event: MouseEvent | PointerEvent) => void,
      options?: DCloseOnClickOutsideOptions,
    ];
  };
}

/**
 * Calls `closeFn` on an outside pointerdown (or click) except within the optional targets.
 */
export default class DCloseOnClickOutside extends Modifier<DCloseOnClickOutsideSignature> {
  declare closeFn: (event: MouseEvent | PointerEvent) => void;

  declare element: Element;
  declare target: Element | null | undefined;
  declare targetSelector: string | undefined;
  declare secondaryTargetSelector: string | undefined;
  #event: "pointerdown" | "click" = "pointerdown";
  // A drag that starts or ends inside clicks the common ancestor, which reads
  // as outside; either end of the press being inside keeps the element open.
  #pressTouchedInside = false;

  constructor(owner: Owner, args: ArgsFor<DCloseOnClickOutsideSignature>) {
    super(owner, args);
    registerDestructor(this, (instance) => instance.cleanup());
  }

  modify(
    element: Element,
    [
      closeFn,
      {
        event = "pointerdown",
        targetSelector,
        secondaryTargetSelector,
        target,
      } = {} as DCloseOnClickOutsideOptions,
    ]: DCloseOnClickOutsideSignature["Args"]["Positional"]
  ) {
    if (this.#event !== event) {
      this.cleanup();
      this.#event = event;
    }
    this.closeFn = closeFn;
    this.element = element;
    this.target = target;
    this.targetSelector = targetSelector;
    this.secondaryTargetSelector = secondaryTargetSelector;

    if (this.#event === "click") {
      document.addEventListener("pointerdown", this.recordPress, true);
      document.addEventListener("pointerup", this.recordRelease, true);
      document.addEventListener("pointercancel", this.clearPress, true);
    }
    document.addEventListener(this.#event, this.check, {
      capture: this.#event === "click",
      passive: true,
    });
  }

  @bind
  recordPress(event: PointerEvent) {
    if (event.isPrimary !== false) {
      this.#pressTouchedInside = this.#isInside(event.target);
    }
  }

  @bind
  recordRelease(event: PointerEvent) {
    if (event.isPrimary !== false && this.#isInside(event.target)) {
      this.#pressTouchedInside = true;
    }
  }

  @bind
  clearPress() {
    this.#pressTouchedInside = false;
  }

  @bind
  check(event: MouseEvent | PointerEvent) {
    const touchedInside = this.#pressTouchedInside && event.detail > 0;
    this.clearPress();
    if (!touchedInside && !this.#isInside(event.target)) {
      this.closeFn(event);
    }
  }

  cleanup() {
    this.clearPress();
    if (this.#event === "click") {
      document.removeEventListener("pointerdown", this.recordPress, true);
      document.removeEventListener("pointerup", this.recordRelease, true);
      document.removeEventListener("pointercancel", this.clearPress, true);
    }
    document.removeEventListener(
      this.#event,
      this.check,
      this.#event === "click"
    );
  }

  #isInside(eventTarget: EventTarget | null): boolean {
    const node = eventTarget as Node | null;
    if (this.element.contains(node)) {
      return true;
    }

    const target =
      this.target ??
      (this.targetSelector && document.querySelector(this.targetSelector));

    return !!(
      (target && target.contains(node)) ||
      (this.secondaryTargetSelector &&
        document.querySelector(this.secondaryTargetSelector)?.contains(node))
    );
  }
}
