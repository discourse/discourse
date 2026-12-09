import { tracked } from "@glimmer/tracking";
import { isDestroying, registerDestructor } from "@ember/destroyable";
import { action } from "@ember/object";
import type DMenuInstance from "discourse/float-kit/lib/d-menu-instance";
import type MenuService from "discourse/float-kit/services/menu";
import {
  MENU_CONTENT_SELECTOR,
  MENU_IDENTIFIER,
} from "discourse/ui-kit/d-reorderable-list/-internals/constants";
import MoveMenu from "discourse/ui-kit/d-reorderable-list/-internals/parts/move-menu";
import type {
  MoveTarget,
  ReorderableDestination,
  ReorderableGroupApi,
  Row,
} from "discourse/ui-kit/d-reorderable-list/types";

/** The arguments the menu reads, resolved per call rather than captured. */
interface MoveMenuArgs {
  group?: Pick<ReorderableGroupApi, "lookupMember" | "destinationTree">;
}

interface MoveMenuCoordinatorOptions<T> {
  /** The service that owns every menu's lifecycle and renders its content. */
  menu: MenuService;

  /** The list's current arguments; never a snapshot. */
  args: () => MoveMenuArgs;

  /** The list's group id, or its standalone default. */
  listId: () => string;

  /** The handle element a row's menu anchors to. */
  handleFor: (key: string) => HTMLElement | undefined;

  /**
   * The row a menu item acts on, called while the menu renders rather than
   * when it opens, so boundary marks reflect the list as it currently stands.
   */
  rowFor: (key: string) => Row<T> | undefined;

  /** The other group members this list can send a row to. */
  siblings: (item: T) => { listId: string; listLabel: string }[];

  /** Commits an in-list move chosen from the menu; true when focus was placed. */
  move: (key: string, target: MoveTarget) => boolean;

  /**
   * Whether a step in this direction, refused at the list's own end, would
   * carry the row into the adjacent group member instead. The menu offers the
   * direction when it would, so what it shows and what the accelerator does
   * stay the same answer.
   */
  canSpill: (target: MoveTarget, item: T) => boolean;

  /** Announces that an explicit cross-list command was refused. */
  onRefusedMove: (key: string) => void;
}

/**
 * The list's move menu, shown through the `menu` service against whichever
 * row's handle was activated.
 *
 * The menu belongs here rather than to the handle: a list is arbitrarily long,
 * and a menu per row is a cost that scales with the wrong thing. The handle
 * carries only the ARIA saying which row is open. The service owns the
 * instance's lifecycle and renders its content at the app root, so this holds
 * no instance of its own beyond the one needed to close on its own terms.
 */
export default class MoveMenuCoordinator<T> {
  /** The row whose menu is open, and the list's only record of it. */
  @tracked openKey: string | null = null;

  #menuService: MenuService;
  #args: () => MoveMenuArgs;
  #listId: () => string;
  #handleFor: (key: string) => HTMLElement | undefined;
  #rowFor: (key: string) => Row<T> | undefined;
  #siblings: (item: T) => { listId: string; listLabel: string }[];
  #move: (key: string, target: MoveTarget) => boolean;
  #canSpill: (target: MoveTarget, item: T) => boolean;
  #onRefusedMove: (key: string) => void;
  #ownership: symbol | null = null;

  /**
   * The menu the service last opened for this list, held only so a close can
   * ask for the trigger not to be refocused. The service's own `close` takes
   * no such option.
   */
  #instance: DMenuInstance | null = null;

  constructor({
    menu,
    args,
    listId,
    handleFor,
    rowFor,
    siblings,
    move,
    canSpill,
    onRefusedMove,
  }: MoveMenuCoordinatorOptions<T>) {
    this.#menuService = menu;
    this.#args = args;
    this.#listId = listId;
    this.#handleFor = handleFor;
    this.#rowFor = rowFor;
    this.#siblings = siblings;
    this.#move = move;
    this.#canSpill = canSpill;
    this.#onRefusedMove = onRefusedMove;

    // The content is rendered by the app-root host, not by this list, so a
    // list torn down while open would otherwise leave a menu anchored to a
    // removed trigger and registered with the service for the app's lifetime.
    registerDestructor(this, () => this.#instance?.destroy());
  }

  /**
   * Opens the move menu against a row's handle.
   *
   * Every row shares one identifier, which is what makes opening a second row's
   * menu close the first: the service enforces one open menu per identifier,
   * across sibling lists as well as within one.
   *
   * @param key - The row whose handle was activated.
   */
  @action
  async openMenu(key: string) {
    const trigger = this.#handleFor(key);
    if (!trigger) {
      return;
    }

    if (this.openKey === key) {
      await this.closeMenu();
      return;
    }

    const row = this.#rowFor(key);
    if (!row?.hasMenu) {
      return;
    }

    const ownership = Symbol("move-menu");
    this.#ownership = ownership;
    this.openKey = key;
    const instance =
      (await this.#menuService.show(trigger, {
        identifier: MENU_IDENTIFIER,
        placement: "bottom-start",
        component: MoveMenu,
        autoUpdate: true,
        // The panel holds only the menu itself, so the float element steps
        // out of the way rather than announcing itself as a dialog around it.
        contentRole: "none",
        // Not the tab trap: nothing shows the reader that Tab has stopped
        // meaning "move on", so Tab instead dismisses the menu and resumes
        // the page's sequence from the handle it was opened at.
        inlineTabOrder: true,
        data: { list: this.#menuData(row.item), key },
        onClose: () => {
          if (this.#ownership === ownership) {
            this.#ownership = null;
            this.openKey = null;
          }
        },
      })) ?? null;

    if (isDestroying(this) || this.#ownership !== ownership) {
      if (this.#ownership === ownership) {
        this.#ownership = null;
      }
      instance?.destroy();
      return;
    }
    this.#instance = instance;

    this.#focusFirstDestination();
  }

  /**
   * Closes the list's menu, if it is open.
   *
   * @param focusTrigger - Whether to hand focus back to the handle the menu
   *   was opened from. False when focus has already moved elsewhere: the
   *   menu's own habit of refocusing its trigger would otherwise drag focus
   *   back to the row the reader just left.
   */
  @action
  async closeMenu(focusTrigger = true) {
    this.#ownership = null;
    this.openKey = null;
    if (this.#instance?.expanded) {
      if (!focusTrigger) {
        // The menu would otherwise restore focus it owned on close; the list
        // places focus itself instead.
        this.#instance.options.focusTarget = () => null;
      }
      await this.#instance.close({ focusTrigger });
    }
  }

  /**
   * A move chosen from the menu: close first, then commit. The close skips
   * the trigger refocus, so the move's own refocus is what places focus — on
   * the handle of the row that actually moved. A move that lands nowhere
   * (an end the neighbour refused) returns focus to the handle instead.
   *
   * @param key - The row to move.
   * @param target - Where to move it.
   */
  @action
  onMenuMove(key: string, target: MoveTarget) {
    this.closeMenu(false);
    if (!this.#move(key, target)) {
      this.#handleFor(key)?.focus({ preventScroll: true });
    }
  }

  /**
   * A cross-list move chosen from the menu, which is the only way to reach
   * another member without a pointer.
   *
   * @param key - The row to move.
   * @param listId - The destination member.
   */
  @action
  async onMenuMoveToList(key: string, listId: string) {
    await this.closeMenu(false);
    if (isDestroying(this)) {
      return;
    }
    const member = this.#args().group?.lookupMember(listId);
    if (
      !member ||
      !member.acceptMove(this.#listId(), key, member.getItems().length, "menu")
    ) {
      this.#onRefusedMove(key);
      this.#handleFor(key)?.focus({ preventScroll: true });
      return;
    }
  }

  /**
   * Puts focus on the first destination, which is always a legitimate landing
   * spot: the menu renders only destinations the row can take.
   *
   * Focused without scrolling: the float is placed asynchronously and can
   * still be sitting at the document origin, so asking the browser to reveal
   * it would throw the reader to the top of the page.
   */
  #focusFirstDestination() {
    const content = document.querySelector(MENU_CONTENT_SELECTOR);
    if (!content) {
      return;
    }
    content
      .querySelector<HTMLElement>('[role="menuitem"]')
      ?.focus({ preventScroll: true });
  }

  /** What the menu part is handed as its list. Row and spill state stay live. */
  #menuData(item: T) {
    const siblings = this.#siblings(item);
    const remaining = new Set(siblings.map(({ listId }) => listId));
    const tree = this.#args().group?.destinationTree?.([...remaining]);
    const coversDestination = (node: ReorderableDestination): boolean =>
      (!node.listId || remaining.delete(node.listId)) &&
      (node.children?.every(coversDestination) ?? true);
    return {
      destinationTree:
        tree?.length && tree.every(coversDestination) && !remaining.size
          ? tree
          : undefined,
      rowFor: (key: string) => this.#rowFor(key),
      // A destination is revalidated when chosen, so retaining the opened
      // menu's choices makes a membership race an announced refusal.
      siblings: () => siblings,
      canSpill: (target: MoveTarget) => this.#canSpill(target, item),
      onMenuMove: (key: string, target: MoveTarget) =>
        this.onMenuMove(key, target),
      onMenuMoveToList: (key: string, listId: string) =>
        this.onMenuMoveToList(key, listId),
    };
  }
}
