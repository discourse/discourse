import Component from "@glimmer/component";
import { DEBUG } from "@glimmer/env";
import { cached } from "@glimmer/tracking";
import type { TOC } from "@ember/component/template-only";
import { assert } from "@ember/debug";
import {
  associateDestroyableChild,
  isDestroying,
  registerDestructor,
} from "@ember/destroyable";
import { hash } from "@ember/helper";
import { action, get } from "@ember/object";
import { guidFor } from "@ember/object/internals";
import type Owner from "@ember/owner";
import { next, schedule } from "@ember/runloop";
import { service } from "@ember/service";
import { modifier } from "ember-modifier";
import type MenuService from "discourse/float-kit/services/menu";
import ElementClassLease from "discourse/lib/element-class-lease";
import type A11yService from "discourse/services/a11y";
import ItemScope from "discourse/ui-kit/-internals/cursor/item-scope";
import { step } from "discourse/ui-kit/-internals/cursor/navigation";
import {
  CHORD_TARGETS,
  MENU_CONTENT_SELECTOR,
} from "discourse/ui-kit/d-reorderable-list/-internals/constants";
import MoveMenuCoordinator from "discourse/ui-kit/d-reorderable-list/-internals/coordinators/move-menu-coordinator";
import ReorderAnnouncer from "discourse/ui-kit/d-reorderable-list/-internals/coordinators/reorder-announcer";
import MoveEngine from "discourse/ui-kit/d-reorderable-list/-internals/engine/move-engine";
import CreateRow from "discourse/ui-kit/d-reorderable-list/-internals/parts/create-row";
import HandlePart from "discourse/ui-kit/d-reorderable-list/-internals/parts/handle";
import HandleSlotPart from "discourse/ui-kit/d-reorderable-list/-internals/parts/handle-slot";
import RemovePart from "discourse/ui-kit/d-reorderable-list/-internals/parts/remove";
import {
  registerReorderTarget,
  registerTouchReorder,
  type ReorderDrop,
} from "discourse/ui-kit/d-reorderable-list/-internals/touch-reorder";
import type {
  DReorderableListSignature,
  MoveTarget,
  ReorderableMenuAction,
  Row,
} from "discourse/ui-kit/d-reorderable-list/types";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import dElement from "discourse/ui-kit/helpers/d-element";
import dDragAndDropSource, {
  type DragPreviewRenderer,
} from "discourse/ui-kit/modifiers/d-drag-and-drop-source";
import { i18n } from "discourse-i18n";

export type {
  ReorderableDestination,
  ReorderableGroupApi,
  ReorderableGroupMember,
  ReorderableMenuAction,
  ReorderableMove,
  ReorderableRowApi,
} from "discourse/ui-kit/d-reorderable-list/types";

/**
 * What the arrow cursor may land on: one per row, its handle where it renders
 * one and the row itself where it does not. A frozen row still belongs to the
 * list the reader is walking, so leaving it out would make the cursor cover a
 * fraction of what is on screen.
 */
const CURSOR_TARGET = ".d-reorderable-list__handle, [data-reorderable-cursor]";
const NO_MENU_ACTIONS = [] as const;

/**
 * The list root, for telling this list's own rows and controls from those of
 * a nested list. Every DOM lookup below has to say which list it means: a
 * bare `querySelector` from the outer root reaches straight through the inner
 * one and answers with its rows.
 */
const LIST_ROOT = ".d-reorderable-list";

/**
 * Controls that demonstrably do nothing with Up and Down, so a press on one
 * can step the cursor from the row it sits in rather than dying there.
 *
 * An allow-list rather than a list of controls to avoid, so the failure
 * direction is safe: a caret, a radio in its group, a slider, a listbox, and
 * anything this does not recognise all keep their keys. A button that opens a
 * popup is excluded because the arrows may open it, which is also what keeps
 * the row's own handle out.
 */
const ARROW_INERT =
  '[role="switch"], [role="checkbox"], button:not([role]):not([aria-haspopup])';

/**
 * Holds the handle's place in a create block while the rows have handles, so
 * what is created starts where the rows' content does.
 */
const CreateHandleSlot: TOC<{ Args: { reserved: boolean } }> = <template>
  {{#if @reserved}}
    <HandleSlotPart />
  {{/if}}
</template>;

/**
 * Menu actions are rebuilt on every recompute, so they are compared by what
 * they show. Their callbacks are not compared, which is why `@menuActions`
 * callbacks must read any state beyond their item when they run.
 */
function sameMenuActions(
  a: readonly ReorderableMenuAction[],
  b: readonly ReorderableMenuAction[]
): boolean {
  return (
    a === b ||
    (a.length === b.length &&
      a.every(
        (menuAction, index) =>
          menuAction.label === b[index]!.label &&
          menuAction.icon === b[index]!.icon &&
          menuAction.destructive === b[index]!.destructive
      ))
  );
}

/**
 * A reorderable list: the standard shell for any surface where the user
 * changes the order of visible rows.
 *
 * The component owns the whole interaction — keyed iteration, the drag
 * handle, the move menu, the keyboard path, boundary state, drop
 * normalization, no-op suppression, focus restoration, and the screen-reader
 * announcement — so a consumer supplies only its row content and one
 * `@onMove` that projects the proposed visible order into its own store.
 * Every input method converges on a single commit: one callback and one
 * announcement per real move, and neither for a move that lands where it
 * started.
 *
 * The handle inside each row is the pointer affordance: the drag source and
 * the move menu's trigger at once. It is also an ordinary tab stop. The list
 * is not a composite widget, since its rows are content carrying their own
 * controls rather than alternatives to choose between, so nothing here manages
 * the tab sequence and every focusable thing in a row is reached in document
 * order.
 *
 * - **Pointer**: drag the handle, or click it and choose a destination. The
 *   menu is the single-pointer path WCAG 2.5.1 and 2.5.7 require, since a
 *   drag alone leaves anyone who cannot perform one with nothing.
 * - **Keyboard**: Tab reaches every handle and every control a row renders.
 *   Enter or Space on a handle opens its move menu through ordinary button
 *   activation, and Escape closes it. There is no mode to enter or leave.
 * - **Accelerators**: on a focused handle, a bare arrow moves focus to the
 *   neighbouring handle, stepping over the rows' own controls. Alt with an
 *   arrow moves the row one step, and Alt with Home/End sends it to an end.
 *   Every accelerator is refused anywhere but a handle, so a row's own field
 *   keeps its arrows and its chords, and none of them is ever the only path:
 *   assistive software that swallows one costs speed rather than access.
 *
 * A move at either end is refused, and the accelerator announces the refusal
 * rather than doing nothing: reaching an end is something the reader should be
 * told, and the silent boundary no-op is one of the failures this component
 * exists to stop surfaces from reinventing. The menu holds only the
 * destinations the row can reach, so the set it publishes to assistive
 * software is the set the cursor can land on. A row that can reach none of
 * them renders no handle rather than one that opens onto nothing. A grouped
 * row keeps its handle as a cross-list drag source but advertises no popup
 * when the menu has no destinations.
 *
 * The list and row elements stay stylable and semantically flexible through
 * `@tag` / `@itemTag` / `@role` / `@itemRole`, which is what lets one
 * component serve plain lists and ARIA table shapes alike.
 *
 * @example
 * ```gjs
 * <DReorderableList
 *   @items={{this.sections}}
 *   @key="id"
 *   @label={{this.sectionLabel}}
 *   @onMove={{this.applyMove}}
 *   class="my-sections"
 * >
 *   <:row as |section|>
 *     <span>{{section.name}}</span>
 *   </:row>
 * </DReorderableList>
 * ```
 */
export default class DReorderableList<T> extends Component<
  DReorderableListSignature<T>
> {
  @service declare a11y: A11yService;
  @service declare menu: MenuService;

  /** Update host-supplied classes without overwriting an active drag's feedback. */
  rowClasses = modifier((element: Element, rows: [Row<T>]) => {
    let names = this.args.rowClass;
    if (typeof names === "function") {
      const [row] = rows;
      names = names(row.item, { index: row.index, movable: row.movable });
    }
    const classes = names?.match(/\S+/g);
    if (classes) {
      const leases = classes.map(
        (name) => new ElementClassLease(element, name)
      );
      return () => leases.forEach((lease) => lease.release());
    }
  });

  /** A manually placed grip still belongs to the row that yielded it. */
  registerHandle = modifier((handle: HTMLElement) => {
    const key = handle.dataset.reorderableHandleKey!;
    this.#handles.set(key, handle);
    return () => {
      if (this.#handles.get(key) === handle) {
        this.#handles.delete(key);
      }
    };
  });

  registerTouchDrag = modifier((handle: HTMLElement) =>
    registerTouchReorder(handle, () => ({
      row: this.#ownRowFor(handle),
      type: this.dragType,
      data: {
        key: handle.dataset.reorderableHandleKey!,
        listId: this.listIdOrDefault,
        item: this.rowFor(handle.dataset.reorderableHandleKey!)?.item,
      },
    }))
  );

  /**
   * Guards the manual-placement contract: a movable row under
   * `@controls="manual"` must place the yielded handle. It is the drag source,
   * the keyboard path and the single-pointer path at once, so a row that omits
   * it has no way to reorder at all. Checked once per row element, after its
   * first render — a consumer that conditionally removes its placed handle
   * later is beyond this guard's reach.
   */
  verifyKeyboardPath = modifier((element: Element) => {
    // The key is read from the element, not taken as an argument: an
    // argument's tracking tag would tear this down and re-run it on every
    // rows recompute instead of once per element.
    if (!DEBUG || !this.isManual) {
      return;
    }
    const key = element.getAttribute("data-reorderable-key") ?? "";
    schedule("afterRender", () => {
      if (isDestroying(this)) {
        return;
      }
      // A sibling can register before this row rerenders with its new destinations.
      // Check the rendered cursor to see whether a handle was yielded.
      if (
        !element.isConnected ||
        element.hasAttribute("data-reorderable-cursor")
      ) {
        return;
      }
      assert(
        `d-reorderable-list: the manual row "${key}" renders no handle — place the yielded handle, which is its only drag, keyboard and single-pointer path`,
        this.#handles.has(key)
      );
    });
  });

  /**
   * Empty group members need a root target. Keeping the modifier static also
   * supports custom list tags rendered through the classic-component wrapper.
   */
  rootDropTarget = modifier((element: Element) => {
    if (!this.acceptsRootDrops) {
      return;
    }
    return registerReorderTarget(element, () => this.dragType, {
      position: "inside",
      canDrop: ({ source }) => this.#canDrop(source),
      onDrop: this.onEmptyRootDrop,
    });
  });

  /** Reading the key from the DOM keeps the registration alive across row refreshes. */
  rowDropTarget = modifier((element: Element) => {
    const key = element.getAttribute("data-reorderable-key")!;
    return registerReorderTarget(element, () => this.dragType, {
      canDrop: ({ source }) => this.#canDrop(source, key),
      onDrop: (event) => this.#onRowDrop(key, event),
    });
  });

  /** Dismisses a move menu whose row no longer belongs to the list. */
  reconcileMenu = modifier(
    (_element: Element, [rows, openKey]: [Row<T>[], string | null]) => {
      if (!openKey || rows.some((row) => row.key === openKey)) {
        return;
      }
      schedule("afterRender", () => {
        if (
          !isDestroying(this) &&
          this.menuCoordinator.openKey === openKey &&
          !this.rowFor(openKey)
        ) {
          this.menuCoordinator.closeMenu(false);
        }
      });
    }
  );

  /**
   * The keyboard accelerators, plus the focus bookkeeping the menu needs.
   *
   * Deliberately not `dRovingFocus`: its composite strategy stamps
   * `tabindex="-1"` on every item and makes the arrows the only way between
   * them, and no ARIA role announces a single tab stop that Tab descends
   * into. Here every handle stays an ordinary tab stop, document order is the
   * tab order, and the arrows are a redundant accelerator over it — never the
   * only path, so software that swallows one costs speed rather than access.
   * Only `ItemScope` and `step` are shared with that modifier.
   *
   * Consumes nothing reactive: the row is resolved at event time.
   */
  moveKeys = modifier((element: Element) => {
    this.#listElement = element;

    const onKeydown = (event: Event) => {
      const { key, altKey, ctrlKey, metaKey, shiftKey, target } =
        event as KeyboardEvent;
      if (!(target instanceof HTMLElement)) {
        return;
      }
      const onCursorTarget = target.matches(CURSOR_TARGET);
      // A control the row renders answers for the arrows only when it has no
      // use for them itself. Everything else keeps its keys, so a caret is
      // safe by construction rather than by the list guessing at types.
      const onInertControl = !onCursorTarget && target.matches(ARROW_INERT);
      if (!onCursorTarget && !onInertControl) {
        return;
      }
      // The listener runs in the capture phase, so an outer list sees a
      // nested list's keys first; without this ownership gate it would answer
      // them, and the chord path below stops propagation.
      if (target.closest(LIST_ROOT) !== element) {
        return;
      }
      if (!altKey) {
        // Modified arrows retain their browser and platform shortcuts.
        if (ctrlKey || metaKey || shiftKey) {
          return;
        }
        const delta = key === "ArrowDown" ? 1 : key === "ArrowUp" ? -1 : 0;
        if (!delta) {
          return;
        }
        event.preventDefault();
        const scope = new ItemScope(
          element as HTMLElement,
          CURSOR_TARGET,
          "skip"
        );
        // A nested list's handles are inside this query too; without the
        // filter the cursor walks into rows belonging to another list.
        const targets = scope
          .all()
          .filter((candidate) => candidate.closest(LIST_ROOT) === element);
        // Resolved through the owning row, so a manual placement nested
        // anywhere in the row still resolves to this list's own target.
        const row = target.closest("[data-reorderable-key]");
        const from = onCursorTarget
          ? targets.indexOf(target)
          : targets.findIndex(
              (candidate) => candidate.closest("[data-reorderable-key]") === row
            );
        const outcome = step(
          from,
          delta,
          targets,
          1,
          "vertical",
          false,
          (item) => scope.isNavigable(item)
        );
        if (outcome.kind === "move") {
          targets[outcome.index].focus();
        }
        return;
      }
      // The chord moves a row, so it belongs to the handle. A cursor row that
      // renders none has nothing to move.
      if (!target.matches(".d-reorderable-list__handle")) {
        return;
      }
      // An Alt chord pressed in a row's own control belongs to that control,
      // and Alt+Arrow is a live shortcut in a text field on several platforms.
      const destination = CHORD_TARGETS[key];
      if (!destination) {
        return;
      }
      const rowKey = target
        .closest("[data-reorderable-key]")
        ?.getAttribute("data-reorderable-key");
      if (!rowKey) {
        return;
      }
      event.preventDefault();
      event.stopPropagation();
      this.#engine.move(rowKey, destination, "keyboard");
    };

    const onFocusIn = (event: Event) => {
      if (!(event.target instanceof Element)) {
        return;
      }
      // A non-portaled menu renders inside the list; its focus must not read
      // as leaving the row, which would close it before a choice was made.
      if (event.target.closest(MENU_CONTENT_SELECTOR)) {
        return;
      }
      // Any focus inside the row counts as being on the row — including in a
      // nested list, so this walks out to the row this list owns.
      const key = this.#ownRowFor(event.target)?.getAttribute(
        "data-reorderable-key"
      );
      if (this.#focusedKey !== (key ?? null)) {
        this.#focusedKey = key ?? null;
        // The menu is anchored to one row, so focus that has moved on would
        // otherwise leave it floating over a row it no longer describes.
        if (
          this.menuCoordinator.openKey &&
          this.menuCoordinator.openKey !== this.#focusedKey
        ) {
          this.menuCoordinator.closeMenu(false);
        }
      }
    };

    const onFocusOut = () => {
      // Deferred past the render that may be moving the row, so only focus
      // that has settled outside the list clears the record.
      next(() => {
        if (
          isDestroying(this) ||
          this.#listElement?.contains(document.activeElement) ||
          document.activeElement?.closest(MENU_CONTENT_SELECTOR)
        ) {
          return;
        }
        this.#focusedKey = null;
      });
    };

    const onRowClick = (event: Event) => {
      if (!(event.target instanceof Element)) {
        return;
      }
      // Interactive content owns its clicks, and the handle is already the
      // menu trigger, so only the row's dead space reaches the focus below.
      if (
        event.target.closest(
          "button, a, input, select, textarea, [tabindex], [contenteditable='true']"
        )
      ) {
        return;
      }
      // A drag-select of row text is not a request to move focus.
      const selection = window.getSelection();
      if (selection && !selection.isCollapsed) {
        return;
      }
      const row = event.target.closest("[data-reorderable-key]");
      // Ownership rather than containment: a nested list's row is contained by
      // this one too, and its dead space belongs to the list it is in.
      if (!row || row.closest(LIST_ROOT) !== element) {
        return;
      }
      this.handleFor(row.getAttribute("data-reorderable-key") ?? "")?.focus();
    };

    element.addEventListener("keydown", onKeydown, { capture: true });
    element.addEventListener("click", onRowClick);
    element.addEventListener("focusin", onFocusIn);
    element.addEventListener("focusout", onFocusOut);
    return () => {
      element.removeEventListener("keydown", onKeydown, { capture: true });
      element.removeEventListener("click", onRowClick);
      element.removeEventListener("focusin", onFocusIn);
      element.removeEventListener("focusout", onFocusOut);
      this.#listElement = null;
    };
  });

  /**
   * A row's handle element, for the row's drag registration to point at.
   *
   * Deliberately untracked: modifiers install children-first, so a row's own
   * handle is in the map before the row's drag registration reads it. Making
   * it reactive only reintroduced the write-after-read this ordering avoids.
   *
   * @param key - The row key.
   */
  handleFor = (key: string): HTMLElement | undefined => this.#handles.get(key);

  /** The list's one move menu. Public: the template reads its state. */
  menuCoordinator: MoveMenuCoordinator<T>;

  /** The list's root element, held for post-move focus restoration. */
  #listElement: Element | null = null;

  /** The private drag discriminator used when the list stands alone. */
  #ownDragType = `d-reorderable-list:${guidFor(this)}`;

  /**
   * Each row's handle element, by key. Serves the manual-placement guard and
   * gives the shared menu something to anchor against when a row asks to open
   * it.
   */
  #handles = new Map<string, HTMLElement>();
  #previousRows: Row<T>[] = [];

  /**
   * The row focus is in, read only by the focus handler that decides whether
   * an open menu has been left behind.
   *
   * Deliberately untracked: the focus indicator is CSS on real DOM focus, so
   * nothing rendered consumes this. Tracking it means a `focusin` fired by the
   * after-render refocus writes a value the same computation has already read,
   * which is a backtracking-rerender assertion.
   */
  #focusedKey: string | null = null;

  /**
   * Everything this list says out loud. Holds the chord-run state, so it also
   * holds the timer that state needs, and cancels it from its own destructor.
   */
  #announcer: ReorderAnnouncer<T>;

  /** Every committed reorder, in-list and cross-list alike. */
  #engine: MoveEngine<T>;

  constructor(owner: Owner, args: DReorderableListSignature<T>["Args"]) {
    super(owner, args);

    this.#announcer = new ReorderAnnouncer<T>({
      a11y: this.a11y,
      getArgs: () => this.args,
      rows: () => this.rows,
    });
    // Without this the announcer is never destroyed, so its destructor never
    // runs and `isDestroying` inside it stays false for the process's life.
    associateDestroyableChild(this, this.#announcer);

    this.#engine = new MoveEngine<T>({
      args: () => this.args,
      rows: () => this.rows,
      listId: () => this.listIdOrDefault,
      announcer: this.#announcer,
      // Stays on the component: it resolves against the list element the
      // keyboard modifier installs on, which does not exist yet here.
      refocusIndex: (index: number) => this.#refocusIndex(index),
    });

    this.menuCoordinator = new MoveMenuCoordinator({
      menu: this.menu,
      args: () => this.args,
      listId: () => this.listIdOrDefault,
      handleFor: (key: string) => this.handleFor(key),
      rowFor: (key: string) => this.rowFor(key),
      siblings: (item) => this.siblings(item),
      move: (key: string, target: MoveTarget) =>
        this.#engine.move(key, target, "menu"),
      canSpill: (target, item) => !!this.#engine.spillTarget(target, item),
      onRefusedMove: (key: string) => this.#engine.announceRefusal(key),
    });
    // Without this the coordinator is never destroyed, so a menu left open at
    // teardown stays registered with the service for the app's lifetime.
    associateDestroyableChild(this, this.menuCoordinator);

    const { group } = this.args;
    if (group && !this.args.listId) {
      // Reported after render rather than thrown here: an exception unwinding
      // a half-built render corrupts it. The list simply stays unregistered,
      // in production too, so the guard covers only the reporting.
      if (DEBUG) {
        schedule("afterRender", () => {
          if (isDestroying(this)) {
            return;
          }
          assert(
            "d-reorderable-list: @listId is required when the list joins a group",
            false
          );
        });
      }
    } else if (group) {
      const unregister = group.registerMember({
        listId: this.args.listId!,
        disabled: () => !!this.args.disabled,
        listLabel: () => this.args.listLabel,
        getItems: () => this.args.items,
        element: () => (this.#listElement as HTMLElement | null) ?? undefined,
        acceptMove: (
          sourceListId: string,
          key: string,
          toIndex: number,
          method: "menu" | "keyboard"
        ) => {
          const move = this.#engine.commitCrossMove(
            sourceListId,
            key,
            toIndex,
            method
          );
          // Focus follows the item across: only the destination can put
          // focus back on the rebuilt row, and only by landing slot.
          if (move) {
            this.#refocusIndex(move.toIndex);
          }
          return move;
        },
        removalProjection: (key: string) => this.#engine.removalProjection(key),
      });
      registerDestructor(this, unregister);
    }

    if (DEBUG && !group && !this.args.onMove) {
      schedule("afterRender", () => {
        if (isDestroying(this)) {
          return;
        }
        assert(
          "d-reorderable-list: @onMove is required when the list does not join a group",
          !!this.args.onMove
        );
      });
    }
  }

  /**
   * The drag discriminator in force: the group's shared token when the list
   * is a member — which is what lets drags travel between members — and a
   * private per-instance one otherwise, so unrelated lists on one page can
   * never accept each other's drags.
   */
  get dragType(): string {
    return this.args.group?.token ?? this.#ownDragType;
  }

  /**
   * The drag preview for a table row. A `tr` photographed alone collapses:
   * its cells take their widths from columns that belong to the table, so the
   * clone is rebuilt inside a table of its own at the measured widths.
   * Undefined for every other row shape, which leaves the browser's own
   * picture in place.
   */
  get rowDragPreview(): DragPreviewRenderer | undefined {
    if (this.itemTag !== "tr") {
      return undefined;
    }
    return ({ container, element }) => {
      const width = element.getBoundingClientRect().width;
      const cellWidths = Array.from(element.children).map(
        (cell) => cell.getBoundingClientRect().width
      );
      const table = document.createElement("table");
      // The original's classes, so the stylesheet reaches the clone the same way
      // it reaches the row: table styling is written from the table down.
      table.className = element.closest("table")?.className ?? "";
      table.style.width = `${width}px`;
      table.style.tableLayout = "fixed";
      const body = document.createElement("tbody");
      const clone = element.cloneNode(true) as HTMLElement;
      Array.from(clone.children).forEach((cell, index) => {
        (cell as HTMLElement).style.width = `${cellWidths[index]}px`;
      });
      body.append(clone);
      table.append(body);
      container.append(table);
      return () => table.remove();
    };
  }

  get listTag(): string {
    return this.args.tag ?? "ul";
  }

  get itemTag(): string {
    return this.args.itemTag ?? "li";
  }

  get removeIcon(): string {
    return this.args.removeIcon ?? "xmark";
  }

  /** The remove control's button weight, flat by default for dense rows. */
  get removeButtonClass(): string {
    return this.args.removeButtonClass ?? "btn-flat";
  }

  /** Whether the list places the remove control itself. */
  get rendersRemove(): boolean {
    return !!this.args.onRemove && !this.isManual;
  }

  /** Whether the remove control is the consumer's to place. */
  get rendersRemoveManually(): boolean {
    return !!this.args.onRemove && this.isManual;
  }

  get isManual(): boolean {
    return this.args.controls === "manual";
  }

  /**
   * Whether a row without a handle keeps the handle's space, so every row's
   * content starts at the same edge. Only when the list places the handles
   * and at least one row has one; a manual layout spaces its own rows.
   */
  get reservesHandleSlot(): boolean {
    return !this.isManual && this.rows.some((row) => row.rendersHandle);
  }

  /** This list's move-payload identity: its group listId, or `"default"`. */
  get listIdOrDefault(): string {
    return this.args.listId ?? "default";
  }

  /**
   * Whether the list's root element accepts drops: only as an empty group
   * member, where there are no rows to land on. Reads `@items` directly
   * rather than `rows`, so the conditional target below re-curries only when
   * the items themselves change — never on drag-state churn.
   */
  get acceptsRootDrops(): boolean {
    return (
      !!this.args.group && this.args.items.length === 0 && !this.args.disabled
    );
  }

  /**
   * The per-row view models: identity, movability, boundary state, and the
   * translated control labels, computed in one pass so the template and the
   * event handlers read one consistent projection of `@items`.
   */
  @cached
  get rows(): Row<T>[] {
    const { disabled, items, label, movable, removable } = this.args;
    const seen = new Set<string>();

    const rows = items.map((item, index) => {
      const key = this.#keyFor(item, index);
      if (DEBUG) {
        assert(
          `d-reorderable-list: duplicate row key "${key}" — every item needs a unique key`,
          !seen.has(key)
        );
        seen.add(key);
      }

      const itemLabel = label(item);
      const rowMovable = !disabled && (movable ? movable(item) : true);
      const canRemove = !disabled && (removable ? removable(item) : true);
      const removeLabel = i18n("reorder.remove", { label: itemLabel });
      const commands = rowMovable ? this.args.menuActions?.(item) : undefined;
      const removeInMenu = !!commands && !!this.args.onRemove && canRemove;
      const menuActions = removeInMenu
        ? [
            ...commands,
            {
              label: removeLabel,
              icon: "trash-can",
              action: () => this.onRemove(key),
              destructive: true,
            },
          ]
        : (commands ?? NO_MENU_ACTIONS);
      return {
        item,
        key,
        index,
        movable: rowMovable,
        menuOnly: !!this.args.menuOnly?.(item),
        isFirst: false,
        isLast: false,
        canMoveUp: false,
        canMoveDown: false,
        showMoveToTop: false,
        showMoveToBottom: false,
        hasMenu: false,
        menuActions,
        removeInMenu,
        rendersHandle: false,
        label: itemLabel,
        handleLabel: i18n(
          menuActions.length ? "reorder.actions" : "reorder.handle",
          {
            label: itemLabel,
          }
        ),
        // The element carrying the description lives inside the handle's
        // button: a bare `span` is not a legal child of `ul` or `tbody`.
        descriptionId: `${guidFor(this)}-move-${index}`,
        removable: canRemove,
        removeLabel,
        yieldControls: rowMovable && this.isManual,
      };
    });

    const movableRows = rows.filter((row) => row.movable);
    const alone = movableRows.length < 2;
    const { group } = this.args;
    const inGroup = !!group;
    // The generation invalidates this after construction-time registry writes
    // without making the registry itself reactive during member construction.
    const groupGeneration = group?.generation();
    const destinationIds = this.#crossListDestinationIds();
    for (const [seqIndex, row] of movableRows.entries()) {
      row.isFirst = seqIndex === 0;
      row.isLast = seqIndex === movableRows.length - 1;
      row.canMoveUp = !alone && !row.isFirst;
      row.canMoveDown = !alone && !row.isLast;
      row.showMoveToTop = seqIndex > 1;
      row.showMoveToBottom = seqIndex < movableRows.length - 2;
      row.hasMenu =
        row.canMoveUp ||
        row.canMoveDown ||
        row.menuActions.length > 0 ||
        (groupGeneration !== undefined &&
          destinationIds.some(
            (listId) => group?.canMoveTo?.(row.item, listId) !== false
          ));
      // A grouped handle remains the cross-list drag source without a menu.
      row.rendersHandle = row.hasMenu || (inGroup && !row.menuOnly);
      row.yieldControls &&= row.rendersHandle;
    }

    return this.#reuseUnchangedRows(rows);
  }

  /**
   * The cross-list destinations this list's move menus offer: the group's
   * other named members. Empty for a standalone list, which is what makes the
   * menu collapse to its four in-list destinations without a conditional at
   * the call site.
   *
   * Handed to the handle as a function rather than an array, so the group is
   * consulted when a menu opens rather than while the row renders — members
   * are still registering at that point.
   */
  @action
  siblings(item: T): { listId: string; listLabel: string }[] {
    const { group } = this.args;
    return (
      group
        ?.siblings(this.listIdOrDefault)
        .filter(({ listId }) => group.canMoveTo?.(item, listId) !== false) ?? []
    );
  }

  /**
   * Removes a row on the reader's behalf: hand the item to the consumer, wait
   * for the removal to actually happen, then say so and leave focus somewhere
   * the reader can act again.
   *
   * Awaited and then verified, rather than assumed. A consumer with a
   * confirmation in front of the removal returns before the reader has
   * answered, so announcing on the call would speak over a row still on
   * screen, and checking the count covers a handler that declined without
   * returning a promise.
   *
   * @param key - The row to remove.
   */
  @action
  async onRemove(key: string) {
    const row = this.rows.find((candidate) => candidate.key === key);
    if (!row?.removable) {
      return;
    }
    const index = row.index;
    const keyUsesIndex = this.args.key === "@index";
    const beforeOccurrences = keyUsesIndex
      ? this.args.items.filter((item) => Object.is(item, row.item)).length
      : 0;
    const controlIndex = this.#removeControls().findIndex(
      (control) =>
        control
          .closest("[data-reorderable-key]")
          ?.getAttribute("data-reorderable-key") === key
    );
    // Captured before the handler runs: whatever it puts in front of the
    // reader takes focus away, and this is where they were.
    const asked = document.activeElement as HTMLElement | null;
    await this.args.onRemove?.(row.item, index);
    if (isDestroying(this)) {
      return;
    }
    const rowRemains = keyUsesIndex
      ? this.args.items.filter((item) => Object.is(item, row.item)).length >=
        beforeOccurrences
      : !!this.rowFor(key);
    if (rowRemains) {
      // Declined: nothing is announced, but a confirmation hands focus back
      // to an element it already detached, so put the reader back.
      this.#restoreLostFocus(() => asked);
      return;
    }
    this.a11y.announce(i18n("reorder.removed", { label: row.label }));
    schedule("afterRender", () => {
      if (isDestroying(this)) {
        return;
      }
      this.#removalFocusTarget(controlIndex)?.focus();
    });
    // Re-asserted once everything else has settled, in case the handler put
    // something in front of the reader that returns focus after this.
    this.#restoreLostFocus(() => this.#removalFocusTarget(controlIndex));
  }

  /**
   * The row a key names, for the menu to read boundary state from while open.
   *
   * @param key - The row key.
   */
  rowFor(key: string): Row<T> | undefined {
    return this.rows.find((row) => row.key === key);
  }

  /**
   * The drop path for the list's own root element, registered only while the
   * list is an empty group member — the one state with no rows to land on.
   *
   * @param event - The target modifier's drop payload.
   */
  @action
  onEmptyRootDrop({ source }: ReorderDrop) {
    if (!this.acceptsRootDrops || this.rows.length > 0) {
      return;
    }
    this.#engine.commitCrossMove(
      source.data.listId as string | undefined,
      source.data.key as string,
      0,
      "drag"
    );
  }

  // Keeping unchanged handles mounted preserves focus and drag registrations across edits.
  #reuseUnchangedRows(rows: Row<T>[]): Row<T>[] {
    this.#previousRows = rows.map((row, index) => {
      const previous = this.#previousRows[index];
      const fields = Object.keys(row) as (keyof Row<T>)[];
      return previous &&
        fields.every((field) =>
          field === "menuActions"
            ? sameMenuActions(previous.menuActions, row.menuActions)
            : previous[field] === row[field]
        )
        ? previous
        : row;
    });
    return this.#previousRows;
  }

  /**
   * Every list a row could leave for, from the menu or by spilling past an
   * end: resolved once per recompute so only `canMoveTo` runs per row.
   */
  #crossListDestinationIds(): string[] {
    const { group, spill } = this.args;
    if (!group) {
      return [];
    }
    const ids = new Set(
      group.siblings(this.listIdOrDefault).map(({ listId }) => listId)
    );
    if (spill) {
      for (const direction of ["previous", "next"] as const) {
        const neighbour = group.neighbour(this.listIdOrDefault, direction);
        if (neighbour) {
          ids.add(neighbour.listId);
        }
      }
    }
    return [...ids];
  }

  #canDrop({ data }: ReorderDrop["source"], targetKey?: string) {
    if (data.listId === this.listIdOrDefault) {
      return targetKey !== undefined && targetKey !== data.key;
    }
    return (
      this.args.group?.canMoveTo?.(data.item as T, this.listIdOrDefault) !==
      false
    );
  }

  /** Resolve both keys against the current rows in case the host refreshed mid-drag. */
  #onRowDrop(targetKey: string, { position, source }: ReorderDrop) {
    const rows = this.rows;
    const targetRow = rows.find((candidate) => candidate.key === targetKey);
    if (!targetRow?.movable) {
      return;
    }

    const sourceListId = source.data.listId as string | undefined;
    if (this.args.group && sourceListId !== this.listIdOrDefault) {
      const toIndex = targetRow.index + (position === "after" ? 1 : 0);
      this.#engine.commitCrossMove(
        sourceListId,
        source.data.key as string,
        toIndex,
        "drag"
      );
      return;
    }

    const sourceRow = rows.find(
      (candidate) => candidate.key === source.data.key
    );
    if (!sourceRow?.movable) {
      return;
    }

    const seq = rows.filter((candidate) => candidate.movable);
    const from = seq.indexOf(sourceRow);
    let to = seq.indexOf(targetRow);
    if (position === "after") {
      to += 1;
    }
    if (from < to) {
      to -= 1;
    }

    this.#engine.commitSeqMove("drag", rows, seq, from, to);
  }

  #keyFor(item: T, index: number): string {
    const { key } = this.args;
    if (key === "@index") {
      return String(index);
    }
    if (key) {
      return String(get(item as object, key));
    }
    return guidFor(item);
  }

  /**
   * The remove control at the departing control's place, or the final one when
   * the departing control was last.
   *
   * @param index - The removed control's index among rendered controls.
   */
  #successorControl(index: number): HTMLElement | undefined {
    const controls = this.#removeControls();
    return controls[index] ?? controls.at(-1);
  }

  #removeControls(): HTMLElement[] {
    return Array.from(
      this.#listElement?.querySelectorAll<HTMLElement>(
        ".d-reorderable-list__remove, [data-reorderable-menu-remove]"
      ) ?? []
    ).filter((control) => control.closest(LIST_ROOT) === this.#listElement);
  }

  /** Finds the next useful control, or makes the list root focusable. */
  #removalFocusTarget(index: number): HTMLElement | undefined {
    const successor = this.#successorControl(index);
    if (successor) {
      return successor;
    }
    const createInput = Array.from(
      this.#listElement?.querySelectorAll<HTMLElement>(
        ".d-reorderable-list__create-input"
      ) ?? []
    ).find((input) => input.closest(LIST_ROOT) === this.#listElement);
    if (createInput) {
      return createInput;
    }
    const list = this.#listElement as HTMLElement | null;
    if (list && !list.hasAttribute("tabindex")) {
      list.setAttribute("tabindex", "-1");
    }
    return list ?? undefined;
  }

  /**
   * Puts focus back only if it was lost, once the runloop has drained.
   *
   * Deferred rather than set directly, because whatever took focus away is
   * still tearing itself down and would land after. Resolved late for the same
   * reason: the element to focus may not exist until that teardown is over.
   *
   * @param candidate - Where focus should go, resolved when this runs.
   */
  #restoreLostFocus(candidate: () => HTMLElement | null | undefined) {
    next(() => {
      if (isDestroying(this)) {
        return;
      }
      const active = document.activeElement;
      if (active && active !== document.body && active.isConnected) {
        return;
      }
      candidate()?.focus();
    });
  }

  /**
   * Takes focus back onto a handle after its row moved in the DOM, which
   * blurs it. Without this a keyboard user lands on the body after one move
   * and cannot make a second.
   *
   * Addressed by visible index rather than by key, and resolved against the
   * projection as it stands after the render. A list keyed by position hands
   * the vacated key to whichever row filled the slot, so a key captured before
   * the move names the wrong row by the time this runs.
   *
   * @param index - The moved row's visible index after the move.
   */
  #refocusIndex(index: number) {
    schedule("afterRender", () => {
      if (isDestroying(this)) {
        return;
      }
      const row = this.rows[index];
      if (!row) {
        return;
      }
      // The registry rather than a query: the handles this list registered are
      // its own by construction, where a descendant selector from the root
      // reaches a nested list's handles as readily as this row's.
      this.handleFor(row.key)?.focus();
      // A moved subtree can register its manually placed handle after this render callback.
      this.#restoreLostFocus(() => this.handleFor(row.key));
    });
  }

  /**
   * The row THIS list owns that contains an element, if any.
   *
   * Rows nest: a list rendered inside a row puts its own rows inside that one,
   * so the innermost `[data-reorderable-key]` above an element frequently
   * belongs to a different list. Walking outwards past those is what makes the
   * answer this list's own row.
   *
   * @param element - Anything inside the list.
   */
  #ownRowFor(element: Element): Element | null {
    let candidate = element.closest("[data-reorderable-key]");
    while (candidate && candidate.closest(LIST_ROOT) !== this.#listElement) {
      candidate =
        candidate.parentElement?.closest("[data-reorderable-key]") ?? null;
    }
    return candidate;
  }

  <template>
    {{#let (dElement this.listTag) as |List|}}
      <List
        class={{dConcatClass
          "d-reorderable-list"
          (if this.acceptsRootDrops "--empty-drop-target")
        }}
        role={{@role}}
        ...attributes
        {{this.rootDropTarget}}
        {{this.moveKeys}}
        {{this.reconcileMenu this.rows this.menuCoordinator.openKey}}
      >
        {{yield to="hint"}}
        {{yield to="header"}}
        {{#if this.rows.length}}
          {{#let
            (dElement this.itemTag) this.reservesHandleSlot
            as |Item reservesHandleSlot|
          }}
            {{#each this.rows key="key" as |row|}}
              {{! Two whole-row branches rather than a conditionally curried
                  modifier: that is re-created on every rows recompute, and
                  re-installing the drop target mid-drag leaves a dead
                  registration. }}
              {{#if row.movable}}
                <Item
                  class="d-reorderable-list__row"
                  data-reorderable-cursor={{unless row.rendersHandle "true"}}
                  data-reorderable-key={{row.key}}
                  role={{@itemRole}}
                  tabindex={{unless row.rendersHandle "-1"}}
                  {{dDragAndDropSource
                    type=this.dragType
                    data=(hash
                      key=row.key listId=this.listIdOrDefault item=row.item
                    )
                    dragHandle=(this.handleFor row.key)
                    dragPreview=this.rowDragPreview
                    disabled=(or row.menuOnly (not row.rendersHandle))
                  }}
                  {{this.rowDropTarget}}
                  {{this.rowClasses row}}
                  {{this.verifyKeyboardPath}}
                >
                  {{#if (and (not this.isManual) row.rendersHandle)}}
                    <HandlePart
                      @isOpen={{eq this.menuCoordinator.openKey row.key}}
                      @onOpen={{this.menuCoordinator.openMenu}}
                      @register={{this.registerHandle}}
                      @registerTouchDrag={{this.registerTouchDrag}}
                      @row={{row}}
                    />
                  {{else if reservesHandleSlot}}
                    <HandleSlotPart />
                  {{/if}}
                  {{yield
                    row.item
                    (hash
                      index=row.index
                      isFirst=row.isFirst
                      isLast=row.isLast
                      movable=row.movable
                      handle=(if
                        row.yieldControls
                        (component
                          HandlePart
                          row=row
                          onOpen=this.menuCoordinator.openMenu
                          isOpen=(eq this.menuCoordinator.openKey row.key)
                          register=this.registerHandle
                          registerTouchDrag=this.registerTouchDrag
                        )
                      )
                      remove=(if
                        (and
                          this.rendersRemoveManually
                          row.removable
                          (not row.removeInMenu)
                        )
                        (component
                          RemovePart
                          row=row
                          icon=this.removeIcon
                          buttonClass=this.removeButtonClass
                          onRemove=this.onRemove
                        )
                      )
                      removeItem=(if
                        (and
                          this.rendersRemoveManually
                          row.removable
                          (not row.removeInMenu)
                        )
                        (fn this.onRemove row.key)
                      )
                    )
                    to="row"
                  }}
                  {{#if
                    (and
                      this.rendersRemove row.removable (not row.removeInMenu)
                    )
                  }}
                    <RemovePart
                      @buttonClass={{this.removeButtonClass}}
                      @icon={{this.removeIcon}}
                      @onRemove={{this.onRemove}}
                      @row={{row}}
                    />
                  {{/if}}
                </Item>
              {{else}}
                {{! A frozen row renders no handle, so the row itself is what the
                    arrow cursor lands on. Out of the tab sequence: Tab reaches
                    the controls the row renders, not the row. }}
                <Item
                  class="d-reorderable-list__row"
                  data-reorderable-cursor="true"
                  data-reorderable-key={{row.key}}
                  role={{@itemRole}}
                  tabindex="-1"
                  {{this.rowClasses row}}
                >
                  {{#if reservesHandleSlot}}
                    <HandleSlotPart />
                  {{/if}}
                  {{yield
                    row.item
                    (hash
                      index=row.index
                      isFirst=row.isFirst
                      isLast=row.isLast
                      movable=row.movable
                    )
                    to="row"
                  }}
                </Item>
              {{/if}}
            {{/each}}
          {{/let}}
        {{else}}
          {{yield to="empty"}}
        {{/if}}
        {{#if @allowCreate}}
          {{#if (has-block "create")}}
            {{yield
              (hash
                handleSlot=(component
                  CreateHandleSlot reserved=this.reservesHandleSlot
                )
              )
              to="create"
            }}
          {{else}}
            <CreateRow
              @itemTag={{this.itemTag}}
              @onCreate={{@onCreate}}
              @reservesHandleSlot={{this.reservesHandleSlot}}
            />
          {{/if}}
        {{/if}}
      </List>
    {{/let}}
  </template>
}
