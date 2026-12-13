import { isCloneElement } from "discourse/float-kit/lib/utils";
import { getTabbableElements, isFocusable } from "./focus-utils.js";

function createGuard() {
  const guard = document.createElement("div");
  guard.tabIndex = 0;
  guard.style.position = "fixed";
  guard.setAttribute("aria-hidden", "true");
  guard.setAttribute("data-d-sheet", "focus-guard");
  return guard;
}

/** Attempt to focus a sheet or trigger without scrolling the page. */
export function tryFocus(
  element?: Element & { focus?: HTMLElement["focus"] }
): boolean {
  element?.focus?.({ preventScroll: true });
  return document.activeElement === element;
}

/** Keep focus within a sheet and its allowed layers until cleanup. */
export default function setupFocusContainment({
  rootElements,
  viewElement,
  getElementFocusedLast,
  setElementFocusedLast,
}: {
  rootElements: readonly Element[];
  viewElement: Element | null;
  getElementFocusedLast: () => Element | null;
  setElementFocusedLast: (element: Element) => void;
}): { guardElements: HTMLDivElement[]; cleanup(): void } {
  const roots = rootElements.filter((element) => element?.isConnected);
  const contains = (element: Element) =>
    roots.some((root) => root.contains(element));
  const canFocus = (element: Element) =>
    roots.includes(element) || (contains(element) && isFocusable(element));
  const fallback = viewElement ?? roots[0];
  const directions = new Map<EventTarget | null, -1 | 1>();
  const focusFrames = new Set<number>();

  const guardElements = roots.flatMap((rootElement) => {
    const before = createGuard();
    const after = createGuard();

    rootElement.insertAdjacentElement("beforebegin", before);
    rootElement.insertAdjacentElement("afterend", after);
    directions.set(before, -1);
    directions.set(after, 1);
    return [before, after];
  });

  const initialFocus = document.activeElement;
  if (initialFocus && canFocus(initialFocus)) {
    setElementFocusedLast(initialFocus);
  }

  const focusFallback = () => {
    const focusedLast = getElementFocusedLast();
    if (focusedLast && canFocus(focusedLast) && tryFocus(focusedLast)) {
      return;
    }

    for (const root of roots) {
      if (getTabbableElements(root).some(tryFocus)) {
        return;
      }
    }
    tryFocus(fallback);
  };

  const handleFocusIn = (event: FocusEvent) => {
    const target = event.target;
    if (!(target instanceof Element) || isCloneElement(target)) {
      return;
    }

    if (canFocus(target)) {
      setElementFocusedLast(target);
      return;
    }

    focusFallback();
  };

  const handleFocusOut = (event: FocusEvent) => {
    const direction = directions.get(event.relatedTarget);
    if (!direction) {
      return;
    }

    const candidates: Element[] = roots.flatMap(getTabbableElements);
    if (direction < 0) {
      candidates.reverse();
    }

    const index = candidates.findIndex((element) => element === event.target);
    if (
      candidates.slice(index + 1).some(tryFocus) ||
      (index > 0 && candidates.slice(0, index).some(tryFocus))
    ) {
      return;
    }

    const target = candidates[index];
    if (!target) {
      tryFocus(fallback);
      return;
    }

    // A single tab stop can only regain focus after the guard has received it.
    event.preventDefault();
    event.stopPropagation();
    const frame = requestAnimationFrame(() => {
      focusFrames.delete(frame);
      tryFocus(target);
    });
    focusFrames.add(frame);
  };

  const handleKeyDown = (event: KeyboardEvent) => {
    if (
      event.key !== "Tab" ||
      (event.target instanceof Element && contains(event.target))
    ) {
      return;
    }

    event.preventDefault();
    event.stopPropagation();
    focusFallback();
  };

  const listeners = new AbortController();
  const { signal } = listeners;
  document.addEventListener("keydown", handleKeyDown, { signal });
  document.addEventListener("focusout", handleFocusOut, { signal });
  document.addEventListener("focusin", handleFocusIn, { signal });

  return {
    guardElements,
    cleanup() {
      listeners.abort();
      for (const frame of focusFrames) {
        cancelAnimationFrame(frame);
      }
      focusFrames.clear();
      for (const guard of guardElements) {
        guard.remove();
      }
    },
  };
}
