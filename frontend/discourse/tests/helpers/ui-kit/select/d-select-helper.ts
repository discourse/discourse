import {
  click,
  fillIn,
  focus,
  getSettledState,
  rerender,
  settled,
  triggerKeyEvent,
  waitUntil,
} from "@ember/test-helpers";
import { getPendingWaiterState } from "@ember/test-waiters";
import DSelectDOM, {
  type DSelectChipRead,
  type DSelectMessageKind,
  type DSelectOptionRead,
  type DSelectScope,
  type DSelectTarget,
} from "discourse/tests/helpers/ui-kit/select/d-select-dom";

/** The waiter that tracks a select's pending load, which `settledWhileLoading` doesn't wait for. */
const LOAD_WAITER = "ember-async-data";

/** The chip surface each removal model removes from, as failures name it. */
const CHIP_SURFACES = new Map([
  ["trigger-chips", "trigger chip"],
  ["panel-chips", "panel field chip"],
  ["strip", "strip item"],
]);

/**
 * Drives a DSelect through its trigger, linked panel, and stable value hooks. Build one with
 * `dSelect()` or `dSelect.byIdentifier()`. Only its type is exported.
 */
class DSelect {
  #dom: DSelectDOM;

  /** Accepts a selector, a select's root or an element inside it, or a resolved DOM. */
  constructor(target: DSelectTarget | DSelectDOM = ".d-select") {
    this.#dom = target instanceof DSelectDOM ? target : new DSelectDOM(target);
  }

  /** Names the select in failure messages: its selector, element or identifier. */
  get description(): string {
    return this.#dom.description;
  }

  /** Clears the held selection through the trigger's clear button. */
  async clear(): Promise<void> {
    await click(this.#required(this.#dom.clearButton, "clear button"));
  }

  /** Closes through the variant's keyboard controller; a closed select is a no-op. */
  async close(): Promise<void> {
    if (!this.#dom.isList && this.#dom.panel) {
      await triggerKeyEvent(this.#dom.controller, "keydown", "Escape");
    }
  }

  /** The select's outer element: its trigger, or a `DSelectList` itself. */
  root(): HTMLElement {
    return this.#dom.root;
  }

  /** Clicking the trigger root opens every variant; an open select is a no-op. */
  async open(): Promise<void> {
    if (!this.#dom.panel) {
      await click(this.root());
    }
  }

  /** The combobox's accessible name, as assistive technology computes it. */
  accessibleName(): string {
    return this.#dom.accessibleName;
  }

  /** The trigger's caret, for checks on its own markup, such as its turn. Fails when none shows. */
  caretElement(): Element {
    return this.#required(this.#dom.caret, "the caret");
  }

  /**
   * Returns the element of the held chip with this value, for checks on the chip's own markup.
   * Fails when the select holds no chip with that value. Check absence with `hasNoChip`.
   */
  chipElement(value: unknown): HTMLElement {
    return this.#dom.chipElement(value);
  }

  /** Reads the held chips, in the order they are shown. */
  chips(): DSelectChipRead[] {
    return this.#dom.readChips();
  }

  /**
   * The element with the combobox role, for checks the helpers don't cover. Fails when no
   * element has the role, such as a closed button select, so a check through it also proves
   * the role.
   */
  combobox(): HTMLElement {
    const element = this.#dom.namedControl;
    if (element.getAttribute("role") !== "combobox") {
      throw new Error(
        `DSelect ${this.description} has no element with the combobox role`
      );
    }
    return element;
  }

  /**
   * The row that creates a value from the search, for checks on its text or markup. It is found by
   * its kind, so a recipe that gives the created value its own key needs no special lookup.
   * Requires an open select, and fails when no create row is listed.
   */
  createOptionElement(): Element {
    return this.#required(this.#dom.createOption(), "the create option");
  }

  /** Focuses the select's own input, or its trigger when it has no input. */
  async focus(): Promise<void> {
    await focus(this.#dom.controller);
  }

  /** The open list's footer, for checks on the content the call site gives it. */
  footerElement(): Element {
    this.#dom.openPanel();
    return this.#required(this.#dom.footer, "the footer");
  }

  /** The text each group header of the open list shows, in order. Requires an open select. */
  groupHeaders(): string[] {
    return this.#dom.groupHeaders();
  }

  /**
   * The icon or glyph the trigger shows before its label, for checks on its own markup, such as an
   * image. Fails when none shows.
   */
  iconElement(): Element {
    return this.#required(this.#dom.icon, "the icon");
  }

  /**
   * The element that shows the held label, for checks on its own markup or position: a
   * typeahead's input, or the trigger's value or placeholder. Fails on a multi-select, which holds
   * chips instead.
   */
  labelElement(): Element {
    if (this.#dom.isMultiple) {
      throw new Error(
        `DSelect ${this.#dom.description} holds chips, not one label; reach a chip with chipElement`
      );
    }
    return this.#required(this.#dom.labelElement, "the label");
  }

  /** The open list's header, for checks on the content the call site gives it. */
  listHeaderElement(): Element {
    this.#dom.openPanel();
    return this.#required(this.#dom.listHeader, "the list header");
  }

  /** The open panel's listbox, for checks on it such as its ARIA. Fails when none shows. */
  listbox(): HTMLElement {
    return this.#required(this.#dom.listbox, "the listbox") as HTMLElement;
  }

  /** The text the open list shows for the `kind` message, or `null` when it shows none. */
  message(kind: DSelectMessageKind): string | null {
    return this.#dom.message(kind);
  }

  /** The held name; a multi-select's names are joined with commas. `""` when nothing is held. */
  name(): string {
    return this.root().dataset.name ?? "";
  }

  /** Reads one listed row by value, or `null` when it isn't listed. Requires an open select. */
  option(value: unknown): DSelectOptionRead | null {
    return (
      this.options().find((option) => option.value === String(value)) ?? null
    );
  }

  /**
   * A listed row's description, for checks on its own markup or position. Requires an open
   * select, and fails when the row has no description.
   */
  optionDescriptionElement(value: unknown): Element {
    return this.#required(
      this.#dom.optionDescription(this.optionElement(value)),
      `the description of row ${String(value)}`
    );
  }

  /**
   * The listed row for a value, as an element, for checks on the row itself (its own markup,
   * full text or classes). Requires an open select, and fails when no row has that value, so a
   * check scoped to the row never falls back to the whole page. Check absence with `hasNoOption`.
   */
  optionElement(value: unknown): HTMLElement {
    return this.#dom.optionElement(value);
  }

  /**
   * The listed rows, in order, for checks on the markup each row draws. Requires an open select.
   * On a windowed list, only the mounted rows.
   */
  optionElements(): HTMLElement[] {
    return this.#dom.options(this.#dom.openPanel());
  }

  /**
   * The icon or glyph a listed row draws before its label, for checks on its own markup, such as
   * an image. Requires an open select, and fails when the row draws none.
   */
  optionIconElement(value: unknown): Element {
    return this.#required(
      this.#dom.optionIcon(this.optionElement(value)),
      `the icon of row ${String(value)}`
    );
  }

  /** Reads the listed rows in order. Requires an open select. */
  options(): DSelectOptionRead[] {
    return this.#dom.readOptions();
  }

  /**
   * The open panel, for checks on the list as a whole, such as its size or its scrolling. On a
   * list, the list itself. Fails on a closed select.
   */
  panelElement(): HTMLElement {
    return this.#dom.openPanel();
  }

  /**
   * Pastes `text` into the search field and resolves with the paste event once the select
   * settles; `defaultPrevented` says whether the select took it. With `{ settle: false }` the
   * field must already be there, and the promise resolves once the select has rendered, before
   * its parser answers. The paste happens before this returns, so a check made before awaiting
   * sees what the select did at once.
   */
  paste(text: string, options?: { settle: false }): Promise<ClipboardEvent> {
    if (options?.settle === false) {
      const event = this.#dispatchPaste(text);
      return rerender().then(() => event);
    }
    return this.#paste(text);
  }

  /** The search field's placeholder, or the trigger's placeholder text. */
  placeholder(): string {
    return this.#dom.placeholder;
  }

  /**
   * Presses a key in the select's own input, the way a keyboard user would.
   *
   * @param key - The key, as `KeyboardEvent.key` names it (`"ArrowDown"`, `"Enter"`).
   * @param modifiers - Modifier keys held during the press.
   */
  async press(
    key: string,
    modifiers?: Parameters<typeof triggerKeyEvent>[3]
  ): Promise<void> {
    await triggerKeyEvent(this.#dom.controller, "keydown", key, modifiers);
  }

  /** The text in the search field, `""` when there is none. */
  query(): string {
    return this.#dom.query;
  }

  /** Removes a held value through whichever surface this select shows held values on. */
  async remove(value: unknown): Promise<void> {
    await this.#removeBy("value", value);
  }

  /** Removes a held value by its label hook, through the same surface as `remove`. */
  async removeByName(name: string): Promise<void> {
    await this.#removeBy("name", name);
  }

  /**
   * Replaces the query, including a typeahead's resting selection label, and resolves once the
   * select settles. With `{ settle: false }` it types into a field that is already there and
   * resolves once the select has rendered, without waiting for its timers or requests, so a
   * test can check the select while it is still reacting. The text is typed before this
   * returns, so a check made before awaiting sees what the select did at once.
   */
  search(text: string, options?: { settle: false }): Promise<void> {
    if (options?.settle === false) {
      const field = this.searchField();
      field.value = text;
      field.dispatchEvent(new Event("input", { bubbles: true }));
      return rerender();
    }
    return this.#search(text);
  }

  /**
   * The field a search types into: a typeahead's input, a button select's panel search or a
   * list's filter. Fails when the select has none, such as a static or closed button select.
   */
  searchField(): HTMLInputElement {
    const field = this.#dom.filter;
    if (!field) {
      throw new Error(
        `DSelect ${this.description} has no search field; open a button select first`
      );
    }
    return field;
  }

  /** Selects an option by its stable value hook. */
  async select(value: unknown): Promise<void> {
    await this.#select("value", value);
  }

  /** Selects an option by logical index, excluding group headers. */
  async selectByIndex(index: number): Promise<void> {
    await this.#select("logicalIndex", index);
  }

  /** Selects an option by its stable name hook. */
  async selectByName(name: string): Promise<void> {
    await this.#select("name", name);
  }

  /** Selects the row whose visible text is exactly `text`. */
  async selectByText(text: string): Promise<void> {
    const rows = await this.#rows();
    const index = this.options().findIndex((option) => option.label === text);
    await click(this.#required(rows[index], `option with text ${text}`));
  }

  /**
   * Selects the create row. With `text`, types it first, since the create row offers what was
   * typed.
   */
  async selectCreate(text?: string): Promise<void> {
    if (text != null) {
      await this.search(text);
    }
    await this.#selectKind("create");
  }

  /** Selects the none row, which clears a single select's value. */
  async selectNone(): Promise<void> {
    await this.#selectKind("none");
  }

  /** The held value; a multi-select's values are joined with commas. `""` when nothing is held. */
  value(): string {
    return this.root().dataset.value ?? "";
  }

  /**
   * Waits until the list has closed. A close removes the list only after the trigger's collapsed
   * state has been painted, so a check right after the key that closes it still finds it open.
   * Settling waits for the close too; use this where settling would also wait for something
   * else, such as a held load. A list never closes, so it returns at once.
   */
  async waitForClose(): Promise<void> {
    if (this.#dom.isList) {
      return;
    }
    await waitUntil(() => !this.#dom.panel, {
      timeoutMessage: `DSelect ${this.#dom.description}: the list did not close`,
    });
  }

  /**
   * Waits for the placeholder rows that stand in for the results while they load. Settling waits
   * for the load itself, so start the load without awaiting it.
   */
  async waitForLoadingList(): Promise<void> {
    await waitUntil(() => this.#dom.loadingList, {
      timeoutMessage: `DSelect ${this.#dom.description}: no loading list showed`,
    });
  }

  /**
   * Waits until the open list shows the `kind` message. Use it for a message that shows while
   * something is pending, such as the loading status, where settling would wait for the load.
   */
  async waitForMessage(kind: DSelectMessageKind): Promise<void> {
    await waitUntil(() => this.#dom.panel && this.#dom.message(kind) != null, {
      timeoutMessage: `DSelect ${this.#dom.description}: no ${kind} message showed`,
    });
  }

  /**
   * Waits for an update to start running, which the trigger shows. Settling waits for the update
   * itself, so start it without awaiting it. Fails on a list, which shows no pending update.
   */
  async waitForPendingUpdate(): Promise<void> {
    await waitUntil(() => this.#dom.updatePending, {
      timeoutMessage: `DSelect ${this.#dom.description}: no update started`,
    });
  }

  #dispatchPaste(text: string): ClipboardEvent {
    const clipboardData = new DataTransfer();
    clipboardData.setData("text/plain", text);
    const event = new ClipboardEvent("paste", {
      bubbles: true,
      cancelable: true,
      clipboardData,
    });
    this.searchField().dispatchEvent(event);
    return event;
  }

  /** Opens a select whose search field lives in its panel; a typeahead's is always there. */
  async #openForSearch(): Promise<void> {
    // A typeahead opens from typing, the way a user starts a search.
    if (!this.root().querySelector(".d-select__input")) {
      await this.open();
    }
  }

  async #paste(text: string): Promise<ClipboardEvent> {
    await this.#openForSearch();
    const event = this.#dispatchPaste(text);
    await settled();
    return event;
  }

  /** Fails instead of pressing the remove control of a value the user can't remove. */
  #refuseLocked(element: Element | null | undefined, key: unknown): void {
    if (element && DSelectDOM.isLocked(element)) {
      throw new Error(
        `DSelect ${this.#dom.description}: ${String(key)} is locked and can't be removed. Check it with hasLockedValue.`
      );
    }
  }

  /** Gives failed actions a diagnostic naming the select and missing target. */
  #required(element: Element | null | undefined, target: string): Element {
    if (!element) {
      throw new Error(
        `DSelect ${this.#dom.description}: ${target} was not found`
      );
    }
    return element;
  }

  async #removeBy(hook: "value" | "name", key: unknown): Promise<void> {
    const removal = this.root().dataset.selectionRemoval ?? "";
    if (removal === "selected-rows") {
      const row = (await this.#rows()).find(
        (option) =>
          option.dataset[hook] === String(key) &&
          option.getAttribute("aria-selected") === "true"
      );
      this.#refuseLocked(row, key);
      await click(this.#required(row, `selected row for ${String(key)}`));
      return;
    }
    const surface = CHIP_SURFACES.get(removal);
    if (!surface) {
      throw new Error(
        `DSelect ${this.#dom.description}: unknown selection removal model`
      );
    }
    // Panel chips and strip items show only while the select is open.
    if (removal !== "trigger-chips") {
      await this.open();
    }
    const chip = this.#dom
      .heldChips()
      .find((element) => element.dataset[hook] === String(key));
    this.#refuseLocked(chip, key);
    await click(
      this.#required(
        chip?.querySelector("button"),
        `${surface} for ${String(key)}`
      )
    );
  }

  /** Opens the select and lists its rows, or none when it doesn't open. */
  async #rows(): Promise<HTMLElement[]> {
    await this.open();
    const panel = this.#dom.panel;
    return panel ? this.#dom.options(panel) : [];
  }

  async #search(text: string): Promise<void> {
    await this.#openForSearch();
    await fillIn(this.searchField(), text);
  }

  /** Compares hook values directly so punctuation never becomes selector syntax. */
  async #select(
    hook: "value" | "name" | "logicalIndex",
    value: unknown
  ): Promise<void> {
    const option = (await this.#rows()).find(
      (element) => element.dataset[hook] === String(value)
    );
    await click(this.#required(option, `option with ${hook} ${String(value)}`));
  }

  async #selectKind(kind: "none" | "create"): Promise<void> {
    const row = (await this.#rows()).find((option) =>
      option.classList.contains(`--${kind}`)
    );
    await click(this.#required(row, `${kind} row`));
  }
}

/**
 * Builds a driver for the one select the target leads to. The target is a selector, the select's
 * root or an element inside it, and it fails if it leads to no select or to several.
 *
 * @param target - What to drive. Defaults to the only select on the page.
 * @returns The driver.
 */
function dSelect(target: DSelectTarget = ".d-select"): DSelect {
  return new DSelect(target);
}

/**
 * Builds a driver for the select whose `@identifier` matches. A call site that renders more than
 * once needs `within`, so the lookup still leads to one select.
 *
 * @param identifier - The `@identifier` the call site passes.
 * @param scope - `within`: where to look, as a selector matching one element or the element itself.
 * @returns The driver.
 */
dSelect.byIdentifier = function (
  identifier: string,
  scope?: DSelectScope
): DSelect {
  return new DSelect(DSelectDOM.byIdentifier(identifier, scope));
};

/**
 * Waits for a select to finish reacting to a change while its load is still pending: one frame,
 * so the browser delivers its resize and mutation reports, then every test waiter, timer and
 * render, except the load's own waiter and network requests. `settled` would wait for the load,
 * so a test that checks the panel mid-load awaits this instead. Start the load without awaiting it.
 */
export async function settledWhileLoading(): Promise<void> {
  await new Promise((resolve) => requestAnimationFrame(resolve));
  await waitUntil(
    () => {
      const state = getSettledState();
      if (
        state.hasRunLoop ||
        state.hasPendingTimers ||
        state.isRenderPending ||
        state.hasPendingTransitions
      ) {
        return false;
      }
      return Object.keys(getPendingWaiterState().waiters).every(
        (name) => name === LOAD_WAITER
      );
    },
    { timeoutMessage: "The select kept working while its load was pending" }
  );
}

export type { DSelect };

export default dSelect;
