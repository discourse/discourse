const REORDER_ANIMATION = Symbol("boards-reorder-animation");

// Keep in sync with the matching CSS vars in boards-board.scss.
export const KANBAN_REORDER_DURATION = 280;
export const KANBAN_MOTION_EASING = "cubic-bezier(0.2, 0, 0, 1)";

export function boardsMotionEnabled() {
  if (typeof window === "undefined") {
    return false;
  }

  return !window.matchMedia?.("(prefers-reduced-motion: reduce)")?.matches;
}

export function captureCardRects(container, { skipCardIds = [] } = {}) {
  const rects = new Map();
  if (!container) {
    return rects;
  }

  const skipIds = new Set(skipCardIds.map(String));

  container
    .querySelectorAll(".discourse-boards-card")
    .forEach((cardElement) => {
      const cardId = cardElement.dataset.cardId;
      if (!cardId || skipIds.has(cardId)) {
        return;
      }

      const rect = cardElement.getBoundingClientRect();
      rects.set(cardId, {
        top: rect.top,
        left: rect.left,
      });
    });

  return rects;
}

export function animateCardReorder(
  container,
  previousRects,
  { skipCardIds = [] } = {}
) {
  if (!boardsMotionEnabled() || !container || !previousRects?.size) {
    return;
  }

  const skipIds = new Set(skipCardIds.map(String));
  const animations = [];
  const cardElements = [
    ...container.querySelectorAll(".discourse-boards-card"),
  ];

  // Measure settled layout: leftover offsets from an interrupted slide would
  // skew both the new deltas and the scrollability check below.
  cardElements.forEach((cardElement) =>
    cardElement[REORDER_ANIMATION]?.cancel()
  );
  const wasScrollable = container.scrollHeight > container.clientHeight + 1;

  cardElements.forEach((cardElement) => {
    const cardId = cardElement.dataset.cardId;
    if (!cardId || skipIds.has(cardId)) {
      return;
    }

    const previousRect = previousRects.get(cardId);
    if (!previousRect) {
      return;
    }

    const currentRect = cardElement.getBoundingClientRect();
    const deltaX = previousRect.left - currentRect.left;
    const deltaY = previousRect.top - currentRect.top;

    if (Math.abs(deltaX) < 1 && Math.abs(deltaY) < 1) {
      return;
    }

    if (!cardElement.animate) {
      return;
    }

    const animation = cardElement.animate(
      [
        {
          transform: `translate3d(${deltaX}px, ${deltaY}px, 0)`,
        },
        {
          transform: "translate3d(0, 0, 0)",
        },
      ],
      {
        duration: KANBAN_REORDER_DURATION,
        easing: KANBAN_MOTION_EASING,
      }
    );

    cardElement[REORDER_ANIMATION] = animation;
    animations.push(animation);

    const clearAnimation = () => {
      if (cardElement[REORDER_ANIMATION] === animation) {
        cardElement[REORDER_ANIMATION] = null;
      }
    };

    animation.onfinish = clearAnimation;
    animation.oncancel = clearAnimation;
  });

  hideOverflowWhileSettling(container, animations, wasScrollable);
}

const SETTLING_CLASS = "discourse-boards-column__cards--settling";
const SETTLING_TOKEN = Symbol("boards-settling-token");

// Cards slide from where they were, and transforms count as scrollable
// overflow: a column that just shrank would flash a scrollbar until they
// land. Columns that already scroll keep theirs. The latest reorder owns the
// class, so an interrupted one cannot leave it behind or clear it early.
function hideOverflowWhileSettling(container, animations, wasScrollable) {
  if (wasScrollable) {
    container[SETTLING_TOKEN] = null;
    container.classList.remove(SETTLING_CLASS);
    return;
  }

  if (!animations.length) {
    if (!container[SETTLING_TOKEN]) {
      container.classList.remove(SETTLING_CLASS);
    }
    return;
  }

  const token = Symbol();
  container[SETTLING_TOKEN] = token;
  container.classList.add(SETTLING_CLASS);

  Promise.allSettled(animations.map((animation) => animation.finished)).then(
    () => {
      if (container[SETTLING_TOKEN] === token) {
        container[SETTLING_TOKEN] = null;
        container.classList.remove(SETTLING_CLASS);
      }
    }
  );
}
