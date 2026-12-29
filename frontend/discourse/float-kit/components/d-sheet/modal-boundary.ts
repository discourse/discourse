import acquireInert from "discourse/float-kit/lib/inert";
import { isCloneElement } from "discourse/float-kit/lib/utils";
import setupFocusContainment from "./focus-containment.ts";

const LIVE_REGION = '[aria-live], [data-live-announcer="true"]';

function sameLayerOrder(
  previous: readonly Element[],
  next: readonly Element[]
) {
  return (
    previous.length === next.length &&
    previous.every((element, index) => element === next[index])
  );
}

/** Find popup hosts that follow the sheet in document order. */
export function detectLayers(viewElement: Element) {
  const detectedElements: Element[] = [];
  const host = viewElement.closest("body > *");
  let candidate = host
    ? host.nextElementSibling
    : document.body.firstElementChild;

  while (candidate) {
    if (
      !candidate.matches("script, [data-d-sheet]") &&
      !isCloneElement(candidate)
    ) {
      detectedElements.push(candidate);
    }
    candidate = candidate.nextElementSibling;
  }

  return detectedElements;
}

function syncInert(
  roots: readonly Element[],
  inertElements: Map<HTMLElement, () => void>
) {
  const protectedRoots = [...roots, ...document.querySelectorAll(LIVE_REGION)];
  const branches = new Set<Element>();
  const outside = new Set<HTMLElement>();

  const visit = (element: Element) => {
    if (protectedRoots.includes(element) || element.matches("head, script")) {
      return;
    }

    if (
      element instanceof HTMLElement &&
      element.getAttribute("role") !== "row" &&
      !protectedRoots.some((root) => element.contains(root))
    ) {
      outside.add(element);
      return;
    }

    branches.add(element);
    for (const child of element.children) {
      visit(child);
    }
  };
  visit(document.documentElement);

  for (const [element, release] of inertElements) {
    if (!outside.delete(element)) {
      release();
      inertElements.delete(element);
    }
  }
  for (const element of outside) {
    const release = acquireInert(element);
    if (release) {
      inertElements.set(element, release);
    }
  }
  return branches;
}

/** Install and release focus guards and background restrictions together. */
export default function setupModalBoundary(options: {
  viewElement: Element;
  rootElements: readonly Element[];
  detectedLayers: readonly Element[];
  recoverFocus: () => void;
  lastFocused?: Element | null;
}) {
  const { viewElement, rootElements, recoverFocus } = options;
  let { detectedLayers, lastFocused = null } = options;
  const { cleanup, guardElements } = setupFocusContainment({
    viewElement,
    rootElements,
    getElementFocusedLast: () => lastFocused,
    setElementFocusedLast: (element) => {
      lastFocused = element;
    },
  });
  const roots = [...rootElements, ...guardElements];
  const inertElements = new Map<HTMLElement, () => void>();
  let branches = syncInert(roots, inertElements);
  let guardsMoved = false;

  const affectsBoundary = ({
    type,
    target,
    addedNodes,
    removedNodes,
  }: MutationRecord) => {
    if (roots.some((root) => root.contains(target))) {
      return false;
    }

    if (type === "attributes") {
      return true;
    }

    if (target instanceof Element && branches.has(target)) {
      return [...addedNodes, ...removedNodes].some(
        (node) => node instanceof Element
      );
    }

    // A new announcement can expose a path through an otherwise inert subtree.
    return [...addedNodes].some(
      (node) =>
        node instanceof Element &&
        (node.matches(LIVE_REGION) || node.querySelector(LIVE_REGION))
    );
  };

  const movesLayer = ({ removedNodes }: MutationRecord) =>
    [...removedNodes].some(
      (node) =>
        node instanceof Element &&
        (roots.includes(node) || node.contains(viewElement))
    );

  const observer = new MutationObserver((mutations) => {
    // Reinsertion can separate a layer from its guards without changing layer order.
    guardsMoved ||= mutations.some(movesLayer);
    const hostsChanged = mutations.some(
      ({ type, target }) =>
        type === "childList" &&
        (target === document.body || target === document.documentElement)
    );
    if (guardsMoved || hostsChanged) {
      const layers = detectLayers(viewElement);
      if (guardsMoved || !sameLayerOrder(layers, detectedLayers)) {
        detectedLayers = layers;
        recoverFocus();
      }
    }
    if (!guardsMoved && mutations.some(affectsBoundary)) {
      branches = syncInert(roots, inertElements);
    }
  });
  observer.observe(document, {
    childList: true,
    subtree: true,
    attributeFilter: ["aria-live", "data-live-announcer"],
  });

  return {
    viewElement,
    get lastFocused() {
      return lastFocused;
    },
    get detectedLayers() {
      return detectedLayers;
    },
    matches(nextRoots: readonly Element[]) {
      return !guardsMoved && sameLayerOrder(rootElements, nextRoots);
    },
    cleanup() {
      observer.disconnect();
      cleanup();
      for (const release of inertElements.values()) {
        release();
      }
    },
  };
}
