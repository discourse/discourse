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

function focus(element) {
  element?.focus?.({ preventScroll: true });
}

export default function setupFocusContainment({
  rootElements,
  viewElement,
  getElementFocusedLast,
  setElementFocusedLast,
}) {
  const roots = rootElements.filter((element) => element?.isConnected);
  const contains = (element) => roots.some((root) => root.contains(element));
  const guards = new Map();
  const focusFrames = new Set();

  for (const rootElement of roots) {
    const before = createGuard();
    const after = createGuard();

    rootElement.insertAdjacentElement("beforebegin", before);
    rootElement.insertAdjacentElement("afterend", after);
    guards.set(before, -1);
    guards.set(after, 1);
  }

  const initialFocus = document.activeElement;
  if (initialFocus && contains(initialFocus)) {
    setElementFocusedLast(initialFocus);
  }

  const focusFallback = () => {
    const focusedLast = getElementFocusedLast();
    if (focusedLast?.isConnected && contains(focusedLast)) {
      focus(focusedLast);
      return;
    }

    focus(roots.flatMap(getTabbableElements)[0] ?? viewElement ?? roots[0]);
  };

  const handleFocusIn = (event) => {
    const target = event.target;
    if (!(target instanceof Element) || isCloneElement(target)) {
      return;
    }

    if (roots.includes(target) || (contains(target) && isFocusable(target))) {
      setElementFocusedLast(target);
      return;
    }

    focusFallback();
  };

  const handleFocusOut = (event) => {
    const direction = guards.get(event.relatedTarget);
    if (!direction) {
      return;
    }

    const tabbableElements = roots.flatMap(getTabbableElements);
    if (tabbableElements.length === 0) {
      focus(viewElement ?? roots[0]);
      return;
    }

    const currentIndex = tabbableElements.indexOf(event.target);
    const edge = direction > 0 ? tabbableElements[0] : tabbableElements.at(-1);
    const target =
      currentIndex === -1
        ? edge
        : (tabbableElements[currentIndex + direction] ?? edge);

    if (target !== event.target) {
      focus(target);
      return;
    }

    // A single tab stop can only regain focus after the guard has received it.
    event.preventDefault();
    event.stopPropagation();
    const frame = requestAnimationFrame(() => {
      focusFrames.delete(frame);
      focus(target);
    });
    focusFrames.add(frame);
  };

  const handleKeyDown = (event) => {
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
    guardElements: [...guards.keys()],
    cleanup() {
      listeners.abort();
      for (const frame of focusFrames) {
        cancelAnimationFrame(frame);
      }
      focusFrames.clear();
      for (const guard of guards.keys()) {
        guard.remove();
      }
    },
  };
}
