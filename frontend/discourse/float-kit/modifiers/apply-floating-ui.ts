import { registerDestructor } from "@ember/destroyable";
import type Owner from "@ember/owner";
import { cancel, next } from "@ember/runloop";
import { waitForPromise } from "@ember/test-waiters";
import { autoUpdate } from "@floating-ui/dom";
import Modifier, { type ArgsFor } from "ember-modifier";
import type { FloatKitTrigger } from "discourse/float-kit/lib/constants";
import type FloatKitInstance from "discourse/float-kit/lib/float-kit-instance";
import {
  type PositioningOptions,
  updatePosition,
} from "discourse/float-kit/lib/update-position";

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

  #pendingUpdate?: ReturnType<typeof next>;
  #resizeObserver?: ResizeObserver;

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

    const { autoUpdate: automatic, constrainHeightToViewport } = this.options;
    if (!automatic) {
      this.update();
      return;
    }

    const updateOptions = typeof automatic === "object" ? { ...automatic } : {};
    if (
      constrainHeightToViewport &&
      updateOptions.elementResize !== false &&
      typeof ResizeObserver === "function"
    ) {
      // Only element resizes must wait until after ResizeObserver delivery.
      // Scroll and layout changes need to reposition the menu before paint.
      updateOptions.elementResize = false;
      this.#resizeObserver = new ResizeObserver(() => {
        this.#pendingUpdate ??= next(() => {
          this.#pendingUpdate = undefined;
          this.update();
        });
      });
      const reference =
        trigger instanceof Element ? trigger : trigger.contextElement;
      if (reference && !updateOptions.animationFrame) {
        this.#resizeObserver.observe(reference);
      }
      this.#resizeObserver.observe(element);
    }

    this.cleanup = autoUpdate(
      trigger,
      element,
      () => this.update(),
      updateOptions
    );
  }

  async update() {
    this.#cancelPendingUpdate();
    if (this.instance.triggerElement?.isConnected === false) {
      return;
    }

    // Positioning is what finally gives a float its size, and it resolves off a promise the
    // test runtime cannot see. Without this, `settled()` returns while the float is still
    // unpositioned, so a test reads it at zero size — and anything that measures the float to
    // decide what to render, such as a virtualized list, computes an empty window from it.
    await waitForPromise(
      updatePosition(this.instance.trigger, this.instance.content, this.options)
    );
  }

  teardown() {
    this.cleanup?.();
    this.cleanup = undefined;
    this.#resizeObserver?.disconnect();
    this.#resizeObserver = undefined;
    this.#cancelPendingUpdate();
  }

  #cancelPendingUpdate() {
    cancel(this.#pendingUpdate);
    this.#pendingUpdate = undefined;
  }
}
