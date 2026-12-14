import { registerDestructor } from "@ember/destroyable";
import { cancel } from "@ember/runloop";
import { service } from "@ember/service";
import Modifier from "ember-modifier";
import { bind } from "discourse/lib/decorators";
import discourseLater from "discourse/lib/later";

function preventDefault(event) {
  event.preventDefault();
}

// Swallows the click that may follow this touch. Returns a function that
// releases the guard shortly after, since clicks from assistive tech come
// without a new touch.
function swallowNextClick() {
  let timer;

  const release = () => {
    cancel(timer);
    window.removeEventListener("click", swallow, true);
    window.removeEventListener("touchstart", release, true);
  };
  const swallow = (event) => {
    event.preventDefault();
    event.stopPropagation();
    release();
  };

  window.addEventListener("click", swallow, true);
  window.addEventListener("touchstart", release, {
    capture: true,
    passive: true,
  });

  return () => {
    cancel(timer);
    timer = discourseLater(release, 500);
  };
}

export default class OnLongPress extends Modifier {
  @service capabilities;

  #pressTriggered = false;
  #releaseClickGuard = null;
  #startX;
  #startY;

  constructor(owner, args) {
    super(owner, args);
    registerDestructor(this, (instance) => instance.cleanup());
  }

  modify(
    element,
    [onLongPressStart, onLongPressEnd, onLongPressCancel],
    { enabled = true, suppressLinkActivation = false }
  ) {
    this.suppressLinkActivation = suppressLinkActivation;

    if (!enabled || !this.capabilities.touch) {
      this.cleanup();
      return;
    }

    this.element = element;
    this.onLongPressStart = onLongPressStart;
    this.onLongPressEnd = onLongPressEnd;
    this.onLongPressCancel = onLongPressCancel;

    this.element.addEventListener("touchstart", this.handleTouchStart, {
      passive: true,
    });
  }

  @bind
  onCancel(event) {
    cancel(this.timeout);

    if (this.#pressTriggered && event?.type === "touchend") {
      event.stopPropagation();
      if (this.suppressLinkActivation) {
        event.preventDefault();
      }
    }

    this.#pressTriggered = false;
    this.#releaseClickGuard?.();
    this.#releaseClickGuard = null;
    this.element.removeEventListener("touchmove", this.handleTouchMove);
    this.element.removeEventListener("touchend", this.onCancel);
    this.element.removeEventListener("touchcancel", this.onCancel);

    this.element.removeEventListener("contextmenu", preventDefault, true);
    this.onLongPressCancel?.(this.element);
  }

  @bind
  handleTouchMove(event) {
    if (this.#pressTriggered) {
      if (this.suppressLinkActivation) {
        // Ancestors' swipe handlers would drag their panel under the open menu.
        event.stopPropagation();
      }
      return;
    }
    if (this.suppressLinkActivation) {
      const touch = event.touches[0];
      if (
        Math.hypot(touch.clientX - this.#startX, touch.clientY - this.#startY) <
        10
      ) {
        return;
      }
    }

    this.onCancel();
  }

  @bind
  handleTouchStart(event) {
    if (event.touches.length > 1) {
      this.onCancel();
      return;
    }
    if (this.suppressLinkActivation) {
      this.#startX = event.touches[0].clientX;
      this.#startY = event.touches[0].clientY;
      // Claim the touch gesture before the row handles a bubbling right-click.
      this.element.addEventListener("contextmenu", preventDefault, true);
    }
    this.onLongPressStart?.(this.element, event);
    this.element.addEventListener("touchmove", this.handleTouchMove, {
      passive: true,
    });
    this.element.addEventListener("touchend", this.onCancel, {
      passive: !this.suppressLinkActivation,
    });
    this.element.addEventListener("touchcancel", this.onCancel);
    this.timeout = discourseLater(() => {
      if (this.isDestroying) {
        return;
      }

      this.#pressTriggered = true;
      this.onLongPressEnd?.(this.element, event);
      if (this.suppressLinkActivation && this.#pressTriggered) {
        // What opened lands under the finger, where iOS as a home screen app
        // still clicks on release.
        this.#releaseClickGuard = swallowNextClick();
      }
    }, 400);
  }

  cleanup() {
    if (!this.element) {
      return;
    }

    this.element.removeEventListener("touchstart", this.handleTouchStart, {
      passive: true,
    });

    this.onCancel();
    this.element = null;
  }
}
