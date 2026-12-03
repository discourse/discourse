import Component from "@glimmer/component";
import type { TOC } from "@ember/component/template-only";
import { concat, fn } from "@ember/helper";
import { on } from "@ember/modifier";
import { action } from "@ember/object";
import DButton from "discourse/ui-kit/d-button";
import DDropdownMenu from "discourse/ui-kit/d-dropdown-menu";
import {
  CHORD_TARGETS,
  TARGET_CHORDS,
} from "discourse/ui-kit/d-reorderable-list/-internals/constants";
import type {
  MoveTarget,
  ReorderableDestination,
  ReorderableMenuAction,
  Row,
} from "discourse/ui-kit/d-reorderable-list/types";
import DShortcut from "discourse/ui-kit/d-shortcut";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import dRovingFocus from "discourse/ui-kit/modifiers/d-roving-focus";
import { i18n } from "discourse-i18n";

interface MoveItemSignature {
  Args: {
    target: string;
    icon: string;
    label: string;
    move: () => void;
  };
}

/**
 * The accelerator a destination answers to, in binding spelling; undefined
 * for a destination with no accelerator, which the shortcut component renders
 * as nothing at all.
 *
 * @param target - The destination, as its own argument names it.
 */
function chordFor(target: string) {
  const key = TARGET_CHORDS[target as MoveTarget];
  return key ? `Alt+${key}` : undefined;
}

/**
 * One destination in the move menu.
 *
 * Only reachable destinations are rendered: an unavailable one would still
 * count in the set the menu publishes to assistive software. The accelerator
 * still reaches the boundary and speaks the refusal in the menu's place.
 *
 * Each destination carries its own modifier class, so a test or page object
 * can name the destination it wants rather than counting menu positions that
 * shift as soon as a group adds a cross-list entry.
 */
const MoveItem: TOC<MoveItemSignature> = <template>
  <DShortcut @keys={{chordFor @target}} as |shortcut|>
    {{! The block form renders no element of its own, so the item is still the
        menu's own child at runtime and the rule is reading the source rather
        than the output. }}
    {{! eslint-disable ember/template-require-context-role }}
    <DButton
      aria-keyshortcuts={{shortcut.aria}}
      class={{dConcatClass
        "btn-transparent d-reorderable-list__move-item"
        (concat "--" @target)
      }}
      role="menuitem"
      @action={{@move}}
      @icon={{@icon}}
      @translatedLabel={{@label}}
    >
      {{! The drawn keys stay out of the accessible name, which the
          keyshortcuts attribute already carries in its own spelling. }}
      <shortcut.Kbd class="d-reorderable-list__move-shortcut" />
    </DButton>
  </DShortcut>
</template>;

const DestinationGroup: TOC<{
  Args: {
    label: string;
    destinations: readonly ReorderableDestination[];
    move: (listId: string) => void;
  };
}> = <template>
  <DDropdownMenu
    aria-label={{@label}}
    class="d-reorderable-list__destinations"
    role="group"
    as |dropdown|
  >
    {{#each @destinations as |node|}}
      <dropdown.item role="none">
        {{#if node.listId}}
          <DButton
            class="btn-transparent d-reorderable-list__move-item --list"
            role="menuitem"
            @action={{fn @move node.listId}}
            @translatedLabel={{node.label}}
          />
        {{else}}
          <span
            aria-hidden="true"
            class="d-reorderable-list__destination-parent"
          >{{node.label}}</span>
        {{/if}}
        {{#if node.children}}
          <DestinationGroup
            @destinations={{node.children}}
            @label={{node.label}}
            @move={{@move}}
          />
        {{/if}}
      </dropdown.item>
    {{/each}}
  </DDropdownMenu>
</template>;

/** What the shared move menu is told to act on. */
interface MoveMenuData {
  /** The list that owns the menu, asked for live row state as it renders. */
  list: {
    destinationTree?: readonly ReorderableDestination[];
    rowFor: (key: string) => Row<unknown> | undefined;
    siblings: () => { listId: string; listLabel: string }[];
    canSpill: (target: MoveTarget) => boolean;
    onMenuMove: (key: string, target: MoveTarget) => void;
    onMenuMoveToList: (key: string, listId: string) => Promise<void>;
  };

  /** The row the menu was opened from. */
  key: string;
}

interface MoveMenuSignature {
  Args: {
    /**
     * The list's `MoveMenuData` for the row the menu was opened from. Typed
     * `unknown` because the menu service delivers `@data` untyped.
     */
    data?: unknown;

    /** Closes the menu, supplied by the menu service. */
    close?: () => void;
  };
}

/**
 * The destinations behind one handle.
 *
 * Rendered by the list's single menu instance rather than per row, so it reads
 * the row it was opened for out of `@data` and asks the list for that row's
 * live state. Boundary marks therefore reflect the list as it stands while the
 * menu is open, not as it stood when the row last rendered.
 *
 * A real menu, so the arrows that move between destinations are a pattern
 * assistive software already names rather than one this list invented. The
 * role goes on the list element here, not through the float's `contentRole`,
 * which reaches only the float's outer wrapper — too far out to own these
 * buttons as items.
 */
export default class MoveMenu extends Component<MoveMenuSignature> {
  get row(): Row<unknown> | undefined {
    return this.#data?.list.rowFor(this.#data.key);
  }

  /**
   * Whether a step is offered at all, which is not the same question as
   * whether it stays inside this list: a row at its own end still moves when
   * the list spills, and the destination is simply the next member.
   */
  get canMoveUp(): boolean {
    return !!this.row?.canMoveUp || this.#canSpill("up");
  }

  get canMoveDown(): boolean {
    return !!this.row?.canMoveDown || this.#canSpill("down");
  }

  /** Whether any direction survived, which is what a divider divides. */
  get hasDirections(): boolean {
    return this.canMoveUp || this.canMoveDown;
  }

  get siblings(): { listId: string; listLabel: string }[] {
    return this.#data?.list.siblings() ?? [];
  }

  get destinationTree() {
    return this.#data?.list.destinationTree;
  }

  /** Changes whenever the set of rendered menu items can, so roving focus refreshes. */
  get menuItemsKey(): string {
    const row = this.row;
    return [
      row?.showMoveToTop,
      this.canMoveUp,
      this.canMoveDown,
      row?.showMoveToBottom,
      this.siblings.length,
      row?.menuActions.length,
    ].join();
  }

  /**
   * `@data`, narrowed to what the list passes.
   *
   * TODO(typescript-pending): the menu service types a content component's
   * `@data` as `unknown`, so a component that needs a narrower type cannot say
   * so. Drop this cast once that option is generic over its data.
   */
  get #data(): MoveMenuData | undefined {
    return this.args.data as MoveMenuData | undefined;
  }

  /**
   * An accelerator pressed inside the menu, routed to the same place choosing
   * the destination goes. Handled on the list element rather than on each
   * destination: a chord aimed at a boundary has no destination in the menu
   * to receive it, and the refusal still has to be spoken.
   *
   * @param event - The keydown that may carry a chord.
   */
  @action
  onKeydown(event: KeyboardEvent) {
    if (!event.altKey) {
      return;
    }
    const target = CHORD_TARGETS[event.key];
    const data = this.#data;
    if (!target || !data) {
      return;
    }
    event.preventDefault();
    event.stopPropagation();
    data.list.onMenuMove(data.key, target);
  }

  @action
  move(target: MoveTarget) {
    const data = this.#data;
    data?.list.onMenuMove(data.key, target);
  }

  @action
  moveToList(listId: string) {
    const data = this.#data;
    return data?.list.onMenuMoveToList(data.key, listId);
  }

  @action
  async runAction(command: ReorderableMenuAction) {
    await this.args.close?.();
    command.action();
  }

  /**
   * Whether the list would carry a row off its own end in this direction.
   *
   * @param target - The step being considered.
   */
  #canSpill(target: MoveTarget): boolean {
    return this.#data?.list.canSpill(target) ?? false;
  }

  <template>
    <DDropdownMenu
      aria-label={{this.row.handleLabel}}
      role="menu"
      {{on "keydown" this.onKeydown}}
      {{dRovingFocus
        orientation="vertical"
        itemSelector='[role="menuitem"]'
        wrap=true
        tabStop=false
        itemsKey=this.menuItemsKey
      }}
      as |dropdown|
    >
      {{#if this.row.showMoveToTop}}
        <dropdown.item role="none">
          <MoveItem
            @icon="angles-up"
            @label={{i18n "reorder.move_to_top"}}
            @move={{fn this.move "top"}}
            @target="top"
          />
        </dropdown.item>
      {{/if}}
      {{#if this.canMoveUp}}
        <dropdown.item role="none">
          <MoveItem
            @icon="arrow-up"
            @label={{i18n "reorder.move_up"}}
            @move={{fn this.move "up"}}
            @target="up"
          />
        </dropdown.item>
      {{/if}}
      {{#if this.canMoveDown}}
        <dropdown.item role="none">
          <MoveItem
            @icon="arrow-down"
            @label={{i18n "reorder.move_down"}}
            @move={{fn this.move "down"}}
            @target="down"
          />
        </dropdown.item>
      {{/if}}
      {{#if this.row.showMoveToBottom}}
        <dropdown.item role="none">
          <MoveItem
            @icon="angles-down"
            @label={{i18n "reorder.move_to_bottom"}}
            @move={{fn this.move "bottom"}}
            @target="bottom"
          />
        </dropdown.item>
      {{/if}}
      {{#if this.siblings.length}}
        {{#if this.hasDirections}}
          {{! Not role="separator": the attribute lands on the list item, and
              the rule it wraps is already one, so naming it here would nest a
              separator inside a separator. }}
          <dropdown.divider role="none" />
        {{/if}}
        {{#if this.destinationTree}}
          <dropdown.subheader role="none">{{i18n
              "reorder.move_to"
            }}</dropdown.subheader>
          <dropdown.item role="none">
            <DestinationGroup
              @destinations={{this.destinationTree}}
              @label={{i18n "reorder.move_to"}}
              @move={{this.moveToList}}
            />
          </dropdown.item>
        {{else}}
          {{#each this.siblings key="listId" as |sibling|}}
            <dropdown.item role="none">
              <MoveItem
                {{! Deliberately not a directional arrow: the list has no idea
                where a sibling sits on the page, so an arrow would point the
                wrong way as often as not. }}
                @icon="right-left"
                @label={{i18n "reorder.move_to_list" list=sibling.listLabel}}
                @move={{fn this.moveToList sibling.listId}}
                @target="list"
              />
            </dropdown.item>
          {{/each}}
        {{/if}}
      {{/if}}
      {{#if
        (and
          this.row.menuActions.length
          (or this.hasDirections this.siblings.length)
        )
      }}
        <dropdown.divider role="none" />
      {{/if}}
      {{#each this.row.menuActions as |command index|}}
        {{#if (and index command.destructive)}}
          <dropdown.divider role="none" />
        {{/if}}
        <dropdown.item role="none">
          <DButton
            class={{dConcatClass
              "btn-transparent"
              (if command.destructive "--danger")
            }}
            role="menuitem"
            @action={{fn this.runAction command}}
            @icon={{command.icon}}
            @translatedLabel={{command.label}}
          />
        </dropdown.item>
      {{/each}}
    </DDropdownMenu>
  </template>
}
