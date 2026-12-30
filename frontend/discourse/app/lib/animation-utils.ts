import { cancel, later, next } from "@ember/runloop";
import { waitForPromise } from "@ember/test-waiters";
import { isTesting } from "discourse/lib/environment";
import { prefersReducedMotion } from "discourse/lib/utilities";

/**
 * How long `waitForPaint` waits for an animation frame before giving up on it. A visible page
 * paints every few milliseconds, so only a page that stopped painting reaches it.
 */
const PAINT_FALLBACK_MS = 100;

/**
 * Resolves once the browser has painted the DOM as it is now: after the next animation frame,
 * then one run loop later. Use it when a later DOM change must reach the browser, and assistive
 * technology, in a separate update from the current one. `afterRender` doesn't do that: it runs
 * before the paint, so changes on either side of it can still go out together. The frame's own
 * callback runs before the paint too, which is why the run loop after it is needed.
 *
 * A hidden page paints no frames, so it resolves at once there, and after a short fallback when
 * no frame comes. Tests that settle wait for it.
 *
 * @returns Resolves after the next paint.
 */
export function waitForPaint(): Promise<void> {
  if (document.hidden) {
    return Promise.resolve();
  }

  return waitForPromise(
    new Promise<void>((resolve) => {
      // Ember's `later` rather than `discourseLater`, which cuts every wait short in tests: the
      // fallback would then fire before the frame it stands in for.
      const fallback = later(() => {
        cancelAnimationFrame(frame);
        resolve();
      }, PAINT_FALLBACK_MS);
      const frame = requestAnimationFrame(() =>
        next(() => {
          cancel(fallback);
          resolve();
        })
      );
    })
  );
}

export function waitForAnimationEnd(element: Element): Promise<void> {
  return waitForPromise(
    new Promise<void>((resolve) => {
      const style = window.getComputedStyle(element);
      const duration = parseFloat(style.animationDuration) * 1000 || 0;
      const delay = parseFloat(style.animationDelay) * 1000 || 0;

      const handleAnimationEnd = () => {
        clearTimeout(timeoutId);
        element.removeEventListener("animationend", handleAnimationEnd);
        resolve();
      };

      // Fallback in case the `animationend` event does not fire (e.g., when no animation is present).
      const timeoutId = setTimeout(
        () => {
          element.removeEventListener("animationend", handleAnimationEnd);
          resolve();
        },
        Math.max(duration + delay + 50, 50)
      );

      element.addEventListener("animationend", handleAnimationEnd);
    })
  );
}

export async function animateClosing(
  element: Element | null | undefined,
  className = "-closing"
): Promise<void> {
  if (!element || prefersReducedMotion() || isTesting()) {
    return;
  }
  element.classList.add(className);

  await waitForAnimationEnd(element);

  element.classList.remove(className);
}
