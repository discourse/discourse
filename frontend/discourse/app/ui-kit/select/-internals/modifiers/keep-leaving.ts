import { registerDestructor } from "@ember/destroyable";
import type Owner from "@ember/owner";
import Modifier, { type ArgsFor } from "ember-modifier";

interface KeepLeavingSignature {
  /** The element whose children may leave. */
  Element: HTMLElement;
  Args: {
    /** Matches the children that leave with an animation. */
    Positional: [selector: string];
  };
}

/**
 * Lets the stylesheet animate a child on its way out. A removed child matching the selector is
 * put back as a copy, in its old place, marked `--leaving`, and taken away once the animations
 * the stylesheet gives `--leaving` have finished. With no animation, because motion is off or
 * reduced, it goes at once.
 *
 * The copy is only a picture of the child: it is inert and hidden from assistive technology, and
 * it drops its ids, so nothing that referred to the child by id reaches it instead.
 */
export default class KeepLeaving extends Modifier<KeepLeavingSignature> {
  #element: HTMLElement | null = null;
  #leaving = new Set<HTMLElement>();
  #observer: MutationObserver | null = null;
  #selector = "";

  #removed = (records: MutationRecord[]): void => {
    const element = this.#element;
    if (!element?.isConnected) {
      return;
    }
    for (const record of records) {
      for (const node of record.removedNodes) {
        if (
          node instanceof HTMLElement &&
          !this.#leaving.has(node) &&
          node.matches(this.#selector)
        ) {
          this.#leave(node, this.#anchor(record));
        }
      }
    }
  };

  /**
   * @param owner - The owner.
   * @param args - The modifier's arguments.
   */
  constructor(owner: Owner, args: ArgsFor<KeepLeavingSignature>) {
    super(owner, args);
    registerDestructor(this, () => this.#cleanup());
  }

  /**
   * Starts watching the element's children.
   *
   * @param element - The element whose children may leave.
   * @param positional - The selector for the children that leave with an animation.
   */
  modify(element: HTMLElement, [selector]: [string]): void {
    this.#selector = `${selector}:not(.--leaving)`;
    if (this.#element === element) {
      return;
    }
    this.#cleanup();
    this.#element = element;
    this.#observer = new MutationObserver(this.#removed);
    this.#observer.observe(element, { childList: true });
  }

  /** The node the copy goes before: where the child was, or the end when that is gone. */
  #anchor(record: MutationRecord): Node | null {
    const element = this.#element!;
    if (record.nextSibling?.parentNode === element) {
      return record.nextSibling;
    }
    if (record.previousSibling?.parentNode === element) {
      return record.previousSibling.nextSibling;
    }
    return null;
  }

  #leave(child: HTMLElement, before: Node | null): void {
    const copy = child.cloneNode(true) as HTMLElement;
    copy.removeAttribute("id");
    copy.querySelectorAll("[id]").forEach((node) => node.removeAttribute("id"));
    copy.classList.add("--leaving");
    copy.inert = true;
    copy.setAttribute("aria-hidden", "true");

    this.#element!.insertBefore(copy, before);
    this.#leaving.add(copy);
    void Promise.allSettled(
      copy.getAnimations().map((animation) => animation.finished)
    ).then(() => {
      this.#leaving.delete(copy);
      copy.remove();
    });
  }

  #cleanup(): void {
    this.#observer?.disconnect();
    this.#observer = null;
    this.#leaving.forEach((copy) => copy.remove());
    this.#leaving.clear();
    this.#element = null;
  }
}
