import { prefersReducedMotion } from "discourse/lib/utilities";
import { capabilities } from "discourse/services/capabilities";

const FOCUS_PREVENTION_CONTAINER_SELECTOR =
  '[data-d-scroll~="scroll-container"], [data-d-sheet~="view"]';

/** Whether the on-screen keyboard appears to have reduced the visual viewport. */
export function isKeyboardVisible(): boolean {
  const visualHeight = window.visualViewport?.height ?? window.innerHeight;
  return window.innerHeight - 200 > visualHeight;
}

/** The scroll behavior for focus changes inside a scroll view. */
export function getFocusScrollBehavior(): ScrollBehavior {
  return prefersReducedMotion() || capabilities.isAndroid
    ? "instant"
    : "smooth";
}

export function isColorOrSelect(
  element: EventTarget | null
): element is HTMLInputElement | HTMLSelectElement {
  if (!element) {
    return false;
  }
  if (element instanceof HTMLInputElement && element.type === "color") {
    return true;
  }
  if (element instanceof HTMLSelectElement) {
    return true;
  }
  return false;
}

export function isPasswordRelatedInput(element: EventTarget | null) {
  if (!(element instanceof HTMLInputElement)) {
    return false;
  }
  if (element.type === "password") {
    return true;
  }
  if (element.type === "text" && element.autocomplete === "username") {
    return true;
  }
  const form = element.closest("form");
  if (form?.querySelector('input[type="password"]')) {
    return true;
  }
  return false;
}

export function isNearViewportBottom(element: Element) {
  const rect = element.getBoundingClientRect();
  const visualHeight = window.visualViewport?.height ?? 0;
  const distanceToBottom = visualHeight - rect.bottom;
  return (
    distanceToBottom > -rect.height / 2 && distanceToBottom < rect.height + 32
  );
}

export function isInsidePreventionContainer(element: Element | null) {
  return Boolean(findEnabledFocusContainer(element));
}

/** A nested view can opt out even when its parent prevents focus scrolling. */
export function findEnabledFocusContainer(target: EventTarget | null) {
  if (!(target instanceof Element)) {
    return null;
  }

  const container = target.closest<HTMLElement>(
    FOCUS_PREVENTION_CONTAINER_SELECTOR
  );
  return container?.dataset.dScrollFocusPrevention === "true"
    ? container
    : null;
}
