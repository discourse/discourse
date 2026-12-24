import { cancel, next as nextRunloop } from "@ember/runloop";
import ItemScope from "discourse/ui-kit/-internals/cursor/item-scope";
import { padding } from "discourse/ui-kit/-internals/scroll-strip/reveal";
import type { DRovingFocusConfig } from "../config.ts";
import { activeSeed } from "../entry-policy.ts";

/** The state transition requested by active-descendant reconciliation. */
export type ActiveReconcileResult =
  | { kind: "preserved" }
  | { kind: "activate"; target: HTMLElement }
  | { kind: "cleared" };

/** Maintains the active-descendant cursor, indicator, and deferred work. */
export default class ActiveDescendantStrategy {
  #scope: ItemScope;
  #config: DRovingFocusConfig;
  #controller: HTMLElement | null;
  #activeId: string | null = null;

  /** Tracks minted item ids so teardown never removes an author-supplied id. */
  #mintedIds = new Set<string>();

  /** Virtualized rows may be replaced after the modifier has reconciled the previous window. */
  #itemsObserver: MutationObserver | null = null;

  /** Pending restoration of the temporarily dropped `aria-activedescendant`. */
  #reannounceTimer?: ReturnType<typeof nextRunloop>;
  #destroyed = false;

  constructor(
    scope: ItemScope,
    config: DRovingFocusConfig,
    controller: HTMLElement | null,
    readonly mintId: () => string,
    readonly onItemsArrived: () => void
  ) {
    this.#scope = scope;
    this.#config = config;
    this.#controller = controller;
  }

  /** The id of the currently highlighted item. */
  get activeId(): string | null {
    return this.#activeId;
  }

  /** Adopts the latest scope, configuration, and controller. */
  update(
    scope: ItemScope,
    config: DRovingFocusConfig,
    controller: HTMLElement | null
  ): void {
    if (this.#config.activeClass !== config.activeClass) {
      this.#clearClass(this.#config.activeClass, this.#scope);
    }
    if (this.#controller !== controller) {
      this.#cancelReannounce();
      this.#controller?.removeAttribute("aria-activedescendant");
      this.#controller = controller;
    }
    this.#scope = scope;
    this.#config = config;
  }

  /** Resolves the item whose id is currently active. */
  current(items: HTMLElement[]): HTMLElement | null {
    return items.find((item) => item.id === this.#activeId) ?? null;
  }

  /** Activates an item and returns its existing or newly minted id. */
  activate(target: HTMLElement): string {
    this.#clearClass(this.#config.activeClass, this.#scope);
    const id = this.#ensureId(target);
    this.#activeId = id;
    if (this.#config.activeClass) {
      target.classList.add(this.#config.activeClass);
    }
    this.#controller?.setAttribute("aria-activedescendant", id);
    this.#scrollIntoView(target);
    this.#observeItems();
    return id;
  }

  /** Clears the virtual cursor, reporting whether one existed. */
  clear(): boolean {
    if (!this.#activeId) {
      return false;
    }
    this.#activeId = null;
    this.stopObservingItems();
    this.#controller?.removeAttribute("aria-activedescendant");
    this.#clearClass(this.#config.activeClass, this.#scope);
    return true;
  }

  /** Temporarily drops and restores the active descendant so it is announced again. */
  reannounce(): boolean {
    const id = this.#activeId;
    const controller = this.#controller;
    if (
      !id ||
      !controller ||
      !this.#scope.items().some((item) => item.id === id)
    ) {
      return false;
    }
    controller.removeAttribute("aria-activedescendant");
    this.#cancelReannounce();
    this.#reannounceTimer = nextRunloop(() => {
      this.#reannounceTimer = undefined;
      if (
        !this.#destroyed &&
        this.#controller === controller &&
        this.#activeId === id &&
        this.#scope.items().some((item) => item.id === id)
      ) {
        controller.setAttribute("aria-activedescendant", id);
      }
    });
    return true;
  }

  /** Cancels observation when the cursor is cleared or the group is torn down. */
  stopObservingItems(): void {
    this.#itemsObserver?.disconnect();
    this.#itemsObserver = null;
  }

  /** Preserves, reseeds, or clears the cursor against the current item set. */
  reconcile(reseed: boolean): ActiveReconcileResult {
    const items = this.#scope.items();
    const current = reseed ? null : this.current(items);
    if (current) {
      if (this.#config.activeClass) {
        this.#clearClass(this.#config.activeClass, this.#scope);
        current.classList.add(this.#config.activeClass);
      }
      this.#controller?.setAttribute("aria-activedescendant", this.#activeId!);
      return { kind: "preserved" };
    }

    const seed = activeSeed(items, this.#config, (item) =>
      this.#scope.isActivatable(item)
    );
    if (seed) {
      this.stopObservingItems();
      return { kind: "activate", target: seed };
    }
    if (!items.length) {
      if (this.#config.entryFocus !== "none") {
        this.#observeItems();
      }
    }
    this.#activeId = null;
    this.#controller?.removeAttribute("aria-activedescendant");
    this.#clearClass(this.#config.activeClass, this.#scope);
    return { kind: "cleared" };
  }

  /** Removes active-descendant artifacts and cancels deferred work. */
  destroy(): void {
    this.#destroyed = true;
    this.stopObservingItems();
    this.#cancelReannounce();
    this.#controller?.removeAttribute("aria-activedescendant");
    this.#clearClass(this.#config.activeClass, this.#scope);
    for (const item of this.#scope.all()) {
      if (this.#mintedIds.has(item.id)) {
        item.removeAttribute("id");
      }
    }
    this.#mintedIds.clear();
    this.#activeId = null;
  }

  #ensureId(item: HTMLElement): string {
    if (!item.id) {
      const id = this.mintId();
      item.id = id;
      this.#mintedIds.add(id);
    }
    return item.id;
  }

  #clearClass(className: string | null, scope: ItemScope): void {
    if (!className) {
      return;
    }
    for (const item of scope.all()) {
      item.classList.remove(className);
    }
  }

  #cancelReannounce(): void {
    if (this.#reannounceTimer) {
      cancel(this.#reannounceTimer);
      this.#reannounceTimer = undefined;
    }
  }

  /**
   * Reconciles a removed cursor or a pending entry seed when windowed rows arrive.
   * A surviving cursor is preserved, including when more rows are appended.
   */
  #observeItems(): void {
    if (this.#itemsObserver) {
      return;
    }
    this.#itemsObserver = new MutationObserver(() => {
      if (this.#destroyed) {
        this.stopObservingItems();
        return;
      }
      const items = this.#scope.items();
      if (this.current(items) || (!this.#activeId && !items.length)) {
        return;
      }
      this.stopObservingItems();
      this.onItemsArrived();
    });
    this.#itemsObserver.observe(this.#scope.container, {
      childList: true,
      subtree: true,
    });
  }

  /**
   * Scrolls only the nearest list scroller, never the page; scrolling every ancestor can move the
   * document while a detached container is still awaiting its anchored position.
   */
  #scrollIntoView(target: HTMLElement): void {
    if (getComputedStyle(target).position === "sticky") {
      return;
    }
    const container = this.#scrollableAncestor(target);
    if (!container) {
      return;
    }
    // Rects see the transforms windowed rows are placed with, but they also carry any ancestor
    // scale, while scrollTop and scroll padding are layout pixels; convert at the boundary.
    const itemRect = target.getBoundingClientRect();
    const containerRect = container.getBoundingClientRect();
    const scale =
      containerRect.height > 0
        ? container.offsetHeight / containerRect.height
        : 1;
    const style = getComputedStyle(container);
    // The scrollport, inside any border.
    const viewTop = containerRect.top + container.clientTop / scale;
    const viewBottom = viewTop + container.clientHeight / scale;
    const top =
      viewTop + padding(style.scrollPaddingTop, container.clientHeight) / scale;
    const bottom =
      viewBottom -
      padding(style.scrollPaddingBottom, container.clientHeight) / scale;
    // As the engine's own reveal does, a row reaching the bottom padding is aligned by
    // its bottom, so one already resting there stays, even with its top in the top
    // padding. A row that would then lose its start past the top edge shows from its
    // start instead.
    const fitsAbove = itemRect.height <= bottom - viewTop;
    if (fitsAbove && itemRect.bottom >= bottom) {
      container.scrollTop += (itemRect.bottom - bottom) * scale;
    } else if (itemRect.bottom > bottom || itemRect.top < top) {
      container.scrollTop -= (top - itemRect.top) * scale;
    }
  }

  /** Finds the nearest vertical scroller without ever returning the document scroller. */
  #scrollableAncestor(element: HTMLElement): HTMLElement | null {
    let node: HTMLElement | null = element.parentElement;
    while (
      node &&
      node !== document.body &&
      node !== document.documentElement
    ) {
      const overflowY = getComputedStyle(node).overflowY;
      // Do not require current overflow: a not-yet-sized intended scroller would be skipped in
      // favor of an unrelated ancestor, while an adjustment on it is harmless.
      if (overflowY === "auto" || overflowY === "scroll") {
        return node;
      }
      node = node.parentElement;
    }
    return null;
  }
}
