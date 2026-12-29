import { registerDestructor } from "@ember/destroyable";
import { cancel } from "@ember/runloop";
import { service } from "@ember/service";
import Modifier from "ember-modifier";
import { bind } from "discourse/lib/decorators";
import discourseLater from "discourse/lib/later";

function preventDefault(event) {
  event.preventDefault();
}

// iOS home screen apps still click where the finger lifts, even when the
// touchend is cancelled.
function swallowReleaseClick(touchend) {
  window.addEventListener(
    "click",
    (event) => {
      if (event.timeStamp - touchend.timeStamp < 300) {
        event.preventDefault();
        event.stopPropagation();
      }
    },
    { capture: true, once: true }
  );
}

export default class OnLongPress extends Modifier {
  @service capabilities;

  #pressTriggered = false;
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
        if (this.capabilities.isiOSPWA) {
          swallowReleaseClick(event);
        }
      }
    }

    this.#pressTriggered = false;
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
        // Keeps ancestor swipe handlers from dragging their panel.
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
