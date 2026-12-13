import { visible } from "discourse/lib/dom-utils";

const FOCUSABLE_SELECTOR = [
  "input:not([disabled]):not([type=hidden])",
  "select:not([disabled])",
  "textarea:not([disabled])",
  "button:not([disabled])",
  "a[href]",
  "area[href]",
  "summary",
  "iframe",
  "object",
  "embed",
  "audio[controls]",
  "video[controls]",
  "[contenteditable]",
  "[tabindex]:not([disabled])",
].join(",");

const TABBABLE_SELECTOR = `:is(${FOCUSABLE_SELECTOR}):not([hidden]):not([tabindex^="-"])`;

function canReceiveFocus(element: Element) {
  if (
    element.matches(":disabled") ||
    element.closest("[aria-hidden='true'], [inert]") ||
    !visible(element)
  ) {
    return false;
  }

  const { visibility } = getComputedStyle(element);
  return visibility !== "hidden" && visibility !== "collapse";
}

export function isFocusable(element: Element) {
  return element.matches(FOCUSABLE_SELECTOR) && canReceiveFocus(element);
}

export function getTabbableElements(container: HTMLElement): HTMLElement[];
export function getTabbableElements(container: Element): Element[];
export function getTabbableElements(container: Element) {
  const elements = [...container.querySelectorAll(TABBABLE_SELECTOR)];
  if (container.matches(TABBABLE_SELECTOR)) {
    elements.unshift(container);
  }
  return elements.filter(canReceiveFocus);
}
