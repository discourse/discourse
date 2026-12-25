const ITEM = "suggestedEditItem";
const VARIANT = "suggestedEditVariant";
const MARKS = "ins, del, .diff-ins, .diff-del";
const CONTAINERS = { UL: "list", OL: "list", BLOCKQUOTE: "quote" };
const MIN_ITEM_HEIGHT = 24;
const MIN_BADGE_DISTANCE = 28;
const MIN_TICK_DISTANCE = 9;

/** The rendered post, in which every item has one set of blocks per variant. */
export default class FullPostContent {
  #edited = new Set();
  #element;

  /** @param {HTMLElement} element */
  constructor(element) {
    this.#element = element;
    for (const insertion of element.querySelectorAll("ins")) {
      const previous = insertion.previousSibling;
      if (previous instanceof Element && previous.matches("del, .diff-del")) {
        insertion.classList.add("--follows-deletion");
      }
    }
  }

  /** Shows one variant of each item, and marks the selected one. */
  show(itemStates) {
    for (const node of this.#element.querySelectorAll(
      "[data-suggested-edit-item]"
    )) {
      const { index, variant, isSelected } = itemStates[node.dataset[ITEM]];
      const shown =
        variant === "edited" && !this.#edited.has(index) ? "after" : variant;
      node.hidden = node.dataset[VARIANT] !== shown;
      node.classList.toggle("is-selected", isSelected);
    }
  }

  /** @returns {number | null} The index of the item a node is part of. */
  itemIndexAt(node) {
    const item = node.closest("[data-suggested-edit-item]");
    return item ? Number(item.dataset[ITEM]) : null;
  }

  /** @returns {{ container: "list" | "quote" | null, code: Element | null }} */
  placeOf(index) {
    const [node] = this.#nodes(index);
    const [suggested] = this.#nodes(index, "after");
    return {
      container: CONTAINERS[node.parentElement.tagName] ?? null,
      code: suggested?.matches("pre") ? suggested : null,
    };
  }

  /** Puts the reviewer's own version of an item where the item is. */
  placeEdited(index, nodes) {
    this.#nodes(index, "edited").forEach((node) => node.remove());
    this.#edited.add(index);

    const [first] = this.#nodes(index);
    const place = [];
    for (
      let node = first;
      node && this.itemIndexAt(node) === index;
      node = node.nextElementSibling
    ) {
      place.push(node);
    }
    first.before(...nodes);

    // One change can affect several places, and an edit only covers the first.
    const elsewhere = this.#nodes(index, "after").filter(
      (node) => !place.includes(node)
    );
    const copies = elsewhere.map((node) => {
      const copy = node.cloneNode(true);
      node.after(copy);
      return copy;
    });

    for (const node of [...nodes, ...copies]) {
      node.dataset[ITEM] = index;
      node.dataset[VARIANT] = "edited";
    }
  }

  /**
   * Measures where the items are, relative to `wrapper`.
   *
   * @param {number} count
   * @param {HTMLElement} wrapper
   * @param {HTMLElement} scroller
   */
  measure(count, wrapper, scroller) {
    const origin = wrapper.getBoundingClientRect();
    const scrollerTop = scroller.getBoundingClientRect().top;
    // The modal is scaled while it opens.
    const scale = origin.height / wrapper.offsetHeight || 1;
    const offset = (origin.top - scrollerTop) / scale + scroller.scrollTop;

    let lastBadge = -Infinity;
    let lastTick = -Infinity;
    const items = Array.from({ length: count }, (_, index) => {
      const { top, bottom, isHidden } = this.#boundsOf(index);
      const start = (top - origin.top) / scale;
      const end = (bottom - origin.top) / scale;
      const badge = Math.max(start, lastBadge + MIN_BADGE_DISTANCE);
      const tick = Math.max(
        ((offset + start) / scroller.scrollHeight) * scroller.clientHeight,
        lastTick + MIN_TICK_DISTANCE
      );
      lastBadge = badge;
      lastTick = tick;
      return {
        isHidden,
        top: badge,
        height: Math.max(end - badge, MIN_ITEM_HEIGHT),
        tick,
      };
    });

    return {
      items,
      height: scroller.clientHeight,
      scrollbarWidth: scroller.offsetWidth - scroller.clientWidth,
    };
  }

  /**
   * @returns {{ top: number, start: number, bottom: number } | null} Where an
   *   item and its marks are on the screen, or null if nothing of it shows.
   */
  marksOf(index) {
    const nodes = this.#nodes(index).filter(isShown);
    if (!nodes.length) {
      return null;
    }

    const marks = nodes
      .flatMap((node) =>
        node.matches(MARKS) ? node : [...node.querySelectorAll(MARKS)]
      )
      .filter(isShown);
    const { top, bottom } = union(marks.length ? marks : nodes);
    return { start: union(nodes).top, top, bottom };
  }

  #boundsOf(index) {
    const nodes = this.#nodes(index);
    const shown = nodes.filter(isShown);
    if (shown.length) {
      return union(shown);
    }

    let previous = nodes[0].previousElementSibling;
    while (previous && !isShown(previous)) {
      previous = previous.previousElementSibling;
    }
    const edge = previous
      ? previous.getBoundingClientRect().bottom
      : nodes[0].parentElement.getBoundingClientRect().top;
    const top = edge - MIN_ITEM_HEIGHT / 2;
    return { top, bottom: top + MIN_ITEM_HEIGHT, isHidden: true };
  }

  #nodes(index, variant) {
    const nodes = [
      ...this.#element.querySelectorAll(
        `[data-suggested-edit-item="${index}"]`
      ),
    ];
    return variant
      ? nodes.filter((node) => node.dataset[VARIANT] === variant)
      : nodes;
  }
}

function isShown(node) {
  return node.getClientRects().length > 0;
}

function union(nodes) {
  const rects = nodes.map((node) => node.getBoundingClientRect());
  return {
    top: Math.min(...rects.map((rect) => rect.top)),
    bottom: Math.max(...rects.map((rect) => rect.bottom)),
  };
}
