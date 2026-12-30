import { registerDestructor } from "@ember/destroyable";
import type Owner from "@ember/owner";
import Modifier, { type ArgsFor } from "ember-modifier";

/** How far the query input may sit under the keyboard before it is worth scrolling. */
const KEYBOARD_OCCLUSION_TOLERANCE = 4;

/** Room left above the keyboard once corrected. */
const KEYBOARD_OCCLUSION_MARGIN = 24;

interface KeepAboveKeyboardSignature {
  /** The query input to keep in view. */
  Element: HTMLElement;
  /** The modifier's arguments. */
  Args: {
    /** Reads whether to correct the input's position right now. */
    Positional: [shouldCorrect: () => boolean];
  };
}

/**
 * Scrolls the focused query input above the iOS keyboard when WebKit leaves it covered. It runs
 * on every `visualViewport` resize and scroll, and compares `rect.bottom` with
 * `visualViewport.height`. `offsetTop` is left out on purpose: with
 * the keyboard up, iPadOS reports one that hides an input under the accessory bar.
 */
export default class KeepAboveKeyboard extends Modifier<KeepAboveKeyboardSignature> {
  #element: HTMLElement | null = null;
  #isListening = false;
  #shouldCorrect: (() => boolean) | null = null;

  #keepAboveKeyboard = (): void => {
    const element = this.#element;
    if (!this.#shouldCorrect?.() || !element?.isConnected) {
      return;
    }

    const viewport = window.visualViewport;
    if (!viewport) {
      return;
    }

    const hidden = element.getBoundingClientRect().bottom - viewport.height;
    if (hidden <= KEYBOARD_OCCLUSION_TOLERANCE) {
      return;
    }

    window.scrollTo({
      top: window.scrollY + hidden + KEYBOARD_OCCLUSION_MARGIN,
      behavior: "instant",
    });
  };

  /**
   * @param owner - The owner.
   * @param args - The modifier's arguments.
   */
  constructor(owner: Owner, args: ArgsFor<KeepAboveKeyboardSignature>) {
    super(owner, args);
    registerDestructor(this, () => this.#cleanup());
  }

  /**
   * Keeps the latest input and reader, and starts listening to the visual viewport once.
   *
   * @param element - The query input.
   * @param positional - The reader that says whether to correct right now.
   */
  modify(
    element: HTMLElement,
    [shouldCorrect]: KeepAboveKeyboardSignature["Args"]["Positional"]
  ): void {
    this.#element = element;
    this.#shouldCorrect = shouldCorrect;

    if (!this.#isListening) {
      // Both events matter: `resize` is the keyboard opening or closing, `scroll` is WebKit
      // moving the page underneath it afterwards.
      window.visualViewport?.addEventListener(
        "resize",
        this.#keepAboveKeyboard
      );
      window.visualViewport?.addEventListener(
        "scroll",
        this.#keepAboveKeyboard
      );
      this.#isListening = true;
    }
  }

  #cleanup(): void {
    window.visualViewport?.removeEventListener(
      "resize",
      this.#keepAboveKeyboard
    );
    window.visualViewport?.removeEventListener(
      "scroll",
      this.#keepAboveKeyboard
    );
    this.#element = null;
    this.#shouldCorrect = null;
    this.#isListening = false;
  }
}
