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
  return !element.closest("[aria-hidden='true'], [inert]") && visible(element);
}

export function isFocusable(element: Element) {
  return element.matches(FOCUSABLE_SELECTOR) && canReceiveFocus(element);
}

// Deactivating a sheet also removes tab stops that are temporarily hidden.
export function getAllTabbableElements(container: Element) {
  const elements = [...container.querySelectorAll(TABBABLE_SELECTOR)];
  if (container.matches(TABBABLE_SELECTOR)) {
    elements.unshift(container);
  }
  return elements;
}

export function getTabbableElements(container: HTMLElement): HTMLElement[];
export function getTabbableElements(container: Element): Element[];
export function getTabbableElements(container: Element) {
  return getAllTabbableElements(container).filter(canReceiveFocus);
}
