import { registerDestructor } from "@ember/destroyable";
import type Owner from "@ember/owner";
import { waitForPromise } from "@ember/test-waiters";
import { autoUpdate } from "@floating-ui/dom";
import Modifier, { type ArgsFor } from "ember-modifier";
import type { FloatKitTrigger } from "discourse/float-kit/lib/constants";
import type FloatKitInstance from "discourse/float-kit/lib/float-kit-instance";
import {
  type PositioningOptions,
  updatePosition,
} from "discourse/float-kit/lib/update-position";
import { bind } from "discourse/lib/decorators";

interface FloatKitApplyFloatingUiSignature {
  Element: HTMLElement;
  Args: {
    Positional: [
      /** The reference the float is anchored to. */
      trigger: FloatKitTrigger,

      /** The positioning options, or `undefined` to use the defaults. */
      options: PositioningOptions | undefined,

      /** The float instance being positioned. */
      instance: FloatKitInstance,
    ];
  };
}

export default class FloatKitApplyFloatingUi extends Modifier<FloatKitApplyFloatingUiSignature> {
  declare instance: FloatKitInstance;
  declare options: PositioningOptions;
  declare cleanup?: () => void;

  #resizes: ResizeObserver | null = null;
  #watchAgain: number | null = null;

  constructor(owner: Owner, args: ArgsFor<FloatKitApplyFloatingUiSignature>) {
    super(owner, args);
    registerDestructor(this, (instance) => instance.teardown());
  }

  modify(
    element: HTMLElement,
    [
      trigger,
      options,
      instance,
    ]: FloatKitApplyFloatingUiSignature["Args"]["Positional"]
  ) {
    instance.content = element;
    this.instance = instance;
    this.options = options ?? {};
    this.teardown();

    // Following a trigger that resizes during the close can cause a ResizeObserver loop.
    if (instance.closing) {
      return;
    }

    if (this.options.autoUpdate) {
      const autoUpdateOptions =
        typeof this.options.autoUpdate === "object"
          ? this.options.autoUpdate
          : {};
      // Size changes are watched here instead, so the float can stop being watched while its
      // own size changes.
      this.cleanup = autoUpdate(trigger, element, this.update, {
        ...autoUpdateOptions,
        elementResize: false,
      });
      if (autoUpdateOptions.elementResize !== false) {
        this.#watchSizes(
          trigger instanceof Element ? trigger : trigger.contextElement,
          element,
          !autoUpdateOptions.animationFrame
        );
      }
    } else {
      this.update();
    }
  }

  @bind
  async update() {
    if (this.instance.triggerElement?.isConnected === false) {
      return;
    }

    const cap = this.#cap();

    // Positioning is what finally gives a float its size, and it resolves off a promise the
    // test runtime cannot see. Without this, `settled()` returns while the float is still
    // unpositioned, so a test reads it at zero size — and anything that measures the float to
    // decide what to render, such as a virtualized list, computes an empty window from it.
    await waitForPromise(
      updatePosition(this.instance.trigger, this.instance.content, this.options)
    );

    // A new height cap resizes the float, possibly inside the browser's ResizeObserver
    // delivery. floating-ui already positioned it at its new size, so it goes unwatched until
    // the next frame: a size change left to deliver would raise a ResizeObserver loop.
    if (this.#cap() !== cap) {
      this.#pauseWatchingFloat();
    }
  }

  teardown() {
    this.cleanup?.();
    this.#resizes?.disconnect();
    this.#resizes = null;
    if (this.#watchAgain !== null) {
      cancelAnimationFrame(this.#watchAgain);
      this.#watchAgain = null;
    }
  }

  /**
   * The height cap `constrainHeightToViewport` set on the float, if any.
   *
   * @returns The cap's CSS value, or an empty string.
   */
  #cap(): string {
    const float = this.instance.content;
    if (!this.options.constrainHeightToViewport || !float) {
      return "";
    }
    const inner = float.querySelector<HTMLElement>(".fk-d-menu__inner-content");
    return (inner ?? float).style.maxHeight;
  }

  /** Stops watching the float's size until the next frame. */
  #pauseWatchingFloat() {
    const resizes = this.#resizes;
    const float = this.instance.content;
    if (!resizes || !float) {
      return;
    }
    resizes.unobserve(float);
    if (this.#watchAgain !== null) {
      cancelAnimationFrame(this.#watchAgain);
    }
    this.#watchAgain = requestAnimationFrame(() => {
      this.#watchAgain = null;
      resizes.observe(float);
    });
  }

  /**
   * Repositions the float when it or its trigger changes size.
   *
   * @param reference - The trigger's element, if it has one.
   * @param float - The float.
   * @param watchReference - Whether to watch the trigger's size.
   */
  #watchSizes(
    reference: Element | undefined,
    float: HTMLElement,
    watchReference: boolean
  ) {
    if (typeof ResizeObserver !== "function") {
      return;
    }
    this.#resizes = new ResizeObserver((entries) => {
      // A float that matches its trigger's size resizes with it, so it isn't watched while it
      // does, as floating-ui's own watcher does.
      if (entries[0]?.target === reference) {
        this.#pauseWatchingFloat();
      }
      this.update();
    });
    if (reference && watchReference) {
      this.#resizes.observe(reference);
    }
    this.#resizes.observe(float);
  }
}
