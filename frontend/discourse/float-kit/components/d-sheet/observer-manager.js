import { cancel } from "@ember/runloop";
import discourseLater from "discourse/lib/later";

export default class ObserverManager {
  #controller;
  #intersectionObserver = null;
  #resizeObserver = null;

  #resizeCallbacks;
  #resizeTargets = { view: null, content: null };
  #initialResizes = new Set();
  #wheelListener = null;
  #wheelInteractionDetected = false;
  #wheelCleanup = null;
  #wheelTimer = null;
  #intersectionFrame = null;

  constructor(controller) {
    this.#controller = controller;
  }

  setupIntersectionObserver() {
    const { view, content } = this.#controller;

    if (!view || !content) {
      return;
    }

    this.cleanupIntersectionObserver();
    if (
      this.#controller.swipeDisabled ||
      this.#controller.swipeOutDisabledWithDetent
    ) {
      return;
    }

    this.#wheelInteractionDetected = false;
    this.#wheelListener = () => {
      this.#wheelInteractionDetected = true;
    };
    window.addEventListener("wheel", this.#wheelListener, {
      passive: true,
      once: true,
    });

    this.#intersectionObserver = new IntersectionObserver(
      (entries) => this.#handleIntersection(entries),
      {
        root: view,
        threshold: [0],
      }
    );

    this.#intersectionObserver.observe(content);
  }

  cleanupIntersectionObserver() {
    this.#cancelIntersectionFrame();
    this.#cleanupWheelSwipeOut();

    if (this.#intersectionObserver) {
      this.#intersectionObserver.disconnect();
      this.#intersectionObserver = null;
    }

    if (this.#wheelListener) {
      window.removeEventListener("wheel", this.#wheelListener);
      this.#wheelListener = null;
    }
  }

  setupResizeObserver(callbacks) {
    this.#resizeCallbacks = callbacks;
    this.#resizeObserver ??= new ResizeObserver((entries) => {
      for (const { target } of entries) {
        const { view, content } = this.#resizeTargets;
        if (target !== view && target !== content) {
          continue;
        }

        if (!this.#initialResizes.delete(target)) {
          this.#resizeCallbacks.onResize?.();
        } else if (target === content) {
          this.#resizeCallbacks.onInitialContentResize?.();
        }
      }
    });

    for (const name of ["view", "content"]) {
      const element = this.#controller[name];
      if (element && element !== this.#resizeTargets[name]) {
        this.#setResizeTarget(name, element);
      }
    }
  }

  resetResizeObservationCycle() {
    for (const [name, element] of Object.entries(this.#resizeTargets)) {
      if (element) {
        this.#setResizeTarget(name, element);
      }
    }
  }

  unobserveResizeTarget(element) {
    for (const name of ["view", "content"]) {
      if (this.#resizeTargets[name] === element) {
        this.#setResizeTarget(name, null);
      }
    }
  }

  cleanup() {
    this.cleanupIntersectionObserver();
    this.#resizeObserver?.disconnect();
    this.#resizeObserver = null;
    this.#resizeCallbacks = null;
    this.#resizeTargets = { view: null, content: null };
    this.#initialResizes.clear();
  }

  #handleIntersection(entries) {
    for (const entry of entries) {
      if (!entry.isIntersecting && this.#controller.state.openness.isOpen) {
        this.#controller.domAttributes?.hideForSwipeOut();

        this.#cancelIntersectionFrame();
        this.#intersectionFrame = requestAnimationFrame(() => {
          this.#intersectionFrame = null;

          if (this.#controller.isDestroying || this.#controller.isDestroyed) {
            return;
          }

          if (this.#wheelInteractionDetected) {
            this.#handleWheelSwipeOut();
          } else {
            this.#triggerSwipeOut();
          }
        });
      }
    }
  }

  #handleWheelSwipeOut() {
    this.#cleanupWheelSwipeOut();

    let lastDeltaY = 100000;

    const blockWheel = (e) => {
      const currentDeltaY = Math.abs(e.deltaY);
      if (lastDeltaY < currentDeltaY) {
        window.removeEventListener("wheel", blockWheel, { passive: false });
      } else {
        e.preventDefault();
      }
      lastDeltaY = currentDeltaY;
    };

    window.addEventListener("wheel", blockWheel, { passive: false });
    this.#wheelCleanup = () =>
      window.removeEventListener("wheel", blockWheel, { passive: false });

    const wheelTimer = discourseLater(() => {
      if (this.#wheelTimer !== wheelTimer) {
        return;
      }

      this.#wheelTimer = null;

      if (this.#controller.isDestroying || this.#controller.isDestroyed) {
        return;
      }

      this.#wheelCleanup?.();
      this.#wheelCleanup = null;
      this.#triggerSwipeOut();
    }, 100);
    this.#wheelTimer = wheelTimer;
  }

  #triggerSwipeOut() {
    if (!this.#controller.state.openness.isOpen) {
      return;
    }

    this.#controller.domAttributes?.disableScrollSnap();
    this.#controller.state.skip.enableClosing();
    this.#controller.handleSwipeOut();
  }

  #cancelIntersectionFrame() {
    if (this.#intersectionFrame === null) {
      return;
    }

    cancelAnimationFrame(this.#intersectionFrame);
    this.#intersectionFrame = null;
  }

  #cleanupWheelSwipeOut() {
    if (this.#wheelTimer) {
      cancel(this.#wheelTimer);
      this.#wheelTimer = null;
    }

    this.#wheelCleanup?.();
    this.#wheelCleanup = null;
  }

  #setResizeTarget(name, element) {
    const previous = this.#resizeTargets[name];
    if (previous) {
      this.#resizeObserver.unobserve(previous);
      this.#initialResizes.delete(previous);
    }

    this.#resizeTargets[name] = element;
    if (element) {
      this.#initialResizes.add(element);
      this.#resizeObserver.observe(element, { box: "border-box" });
    }
  }
}
