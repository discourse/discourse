const FOCUS_PREVENTION_CONTAINER_SELECTOR =
  '[data-d-scroll~="scroll-container"], [data-d-sheet~="view"]';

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
  return findClosestFocusPreventionContainer(element)?.matches(
    '[data-d-scroll-focus-prevention="true"]'
  );
}

export function findClosestFocusPreventionContainer(element: Element | null) {
  return element?.closest<HTMLElement>(FOCUS_PREVENTION_CONTAINER_SELECTOR);
}
