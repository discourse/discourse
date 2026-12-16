import { click, fillIn, focus, triggerKeyEvent } from "@ember/test-helpers";
import DSelectDOM, {
  type DSelectChipRead,
  type DSelectOptionRead,
  type DSelectScope,
  type DSelectTarget,
} from "discourse/tests/helpers/ui-kit/select/d-select-dom";

/** Drives a DSelect through its trigger, linked panel, and stable value hooks. */
export class DSelect {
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
    await click(
      this.#required(
        this.element().querySelector(".d-select__clear"),
        "clear button"
      )
    );
  }

  /** Closes through the variant's keyboard controller; a closed select is a no-op. */
  async close(): Promise<void> {
    if (!this.#dom.isList && this.#dom.panel) {
      await triggerKeyEvent(this.#dom.controller, "keydown", "Escape");
    }
  }

  /** Returns the resolved trigger root. */
  element(): HTMLElement {
    return this.#dom.root;
  }

  /** Clicking the trigger root opens every variant; an open select is a no-op. */
  async open(): Promise<void> {
    if (!this.#dom.panel) {
      await click(this.element());
    }
  }

  /** The combobox's accessible name, as assistive technology computes it. */
  accessibleName(): string {
    return this.#dom.accessibleName;
  }

  /** Reads the held chips, in the order they are shown. */
  chips(): DSelectChipRead[] {
    return this.#dom.readChips();
  }

  /** The element that carries the combobox role, for checks the helpers don't cover. */
  combobox(): HTMLElement {
    return this.#dom.combobox;
  }

  /** Focuses the select's own input, or its trigger when it has no input. */
  async focus(): Promise<void> {
    await focus(this.#dom.controller);
  }

  /** Reads one listed row by value, or `null` when it isn't listed. Requires an open select. */
  option(value: unknown): DSelectOptionRead | null {
    return (
      this.options().find((option) => option.value === String(value)) ?? null
    );
  }

  /** Reads the listed rows in order. Requires an open select. */
  options(): DSelectOptionRead[] {
    return this.#dom.readOptions();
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

  /** Replaces the query, including a typeahead's resting selection label. */
  async search(text: string): Promise<void> {
    await this.open();
    await fillIn(this.#required(this.#dom.filter, "filter input"), text);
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
    await this.open();
    const panel = this.#dom.panel;
    const rows = panel ? this.#dom.options(panel) : [];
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
    switch (this.element().dataset.selectionRemoval) {
      case "trigger-chips":
        return this.#removeChip(
          this.element(),
          ".d-select__chip",
          hook,
          key,
          "trigger chip"
        );
      case "panel-chips":
        await this.open();
        return this.#removeChip(
          this.#dom.panel,
          ".d-select__chips.--field .d-select__chip",
          hook,
          key,
          "panel field chip"
        );
      case "strip":
        await this.open();
        return this.#removeChip(
          this.#dom.panel,
          ".d-select__strip-item",
          hook,
          key,
          "strip item"
        );
      case "selected-rows":
        return this.#removeSelectedRowBy(hook, key);
      default:
        throw new Error(
          `DSelect ${this.#dom.description}: unknown selection removal model`
        );
    }
  }

  async #removeChip(
    root: HTMLElement | null,
    selector: string,
    hook: "value" | "name",
    key: unknown,
    kind: string
  ): Promise<void> {
    const chip = Array.from(
      root?.querySelectorAll<HTMLElement>(selector) ?? []
    ).find((element) => element.dataset[hook] === String(key));
    await click(
      this.#required(
        chip?.querySelector("button"),
        `${kind} for ${String(key)}`
      )
    );
  }

  async #removeSelectedRowBy(
    hook: "value" | "name",
    key: unknown
  ): Promise<void> {
    await this.open();
    const panel = this.#dom.panel;
    const row =
      panel &&
      this.#dom
        .options(panel)
        .find(
          (option) =>
            option.dataset[hook] === String(key) &&
            option.getAttribute("aria-selected") === "true"
        );
    await click(this.#required(row, `selected row for ${String(key)}`));
  }

  /** Compares hook values directly so punctuation never becomes selector syntax. */
  async #select(
    hook: "value" | "name" | "logicalIndex",
    value: unknown
  ): Promise<void> {
    await this.open();
    const panel = this.#dom.panel;
    const option =
      panel &&
      this.#dom
        .options(panel)
        .find((element) => element.dataset[hook] === String(value));
    await click(this.#required(option, `option with ${hook} ${String(value)}`));
  }

  async #selectKind(kind: "none" | "create"): Promise<void> {
    await this.open();
    const panel = this.#dom.panel;
    const row = panel?.querySelector<HTMLElement>(`[role="option"].--${kind}`);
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

export default dSelect;
