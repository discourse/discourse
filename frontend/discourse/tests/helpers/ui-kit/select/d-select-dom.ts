import { findAll } from "@ember/test-helpers";
import { computeAccessibleName } from "dom-accessibility-api";
import { correctedAccessibleName } from "discourse/lib/load-accessible-name";

const accessibleName = correctedAccessibleName(computeAccessibleName);

/**
 * What a test can point a select helper at: a selector, the select's root or any element inside
 * it, or a driver that already resolved one.
 */
export type DSelectTarget =
  | string
  | HTMLElement
  | { root(): HTMLElement; readonly description: string };

/** The element that shows each message the open list can show, by kind. */
const MESSAGES = {
  empty: ".d-select__empty",
  error: ".d-select__error",
  limit: ".d-select__limit",
  loading: ".d-select__loading-status",
  minChars: ".d-select__min-chars",
  moreResults: ".d-select__narrow",
  typeHint: ".d-select__type-hint",
} as const;

/** A message the open list can show: the empty result, a limit, a hint, an error or loading. */
export type DSelectMessageKind = keyof typeof MESSAGES;

/** What a test reads from one listed row. */
export interface DSelectOptionRead {
  /** The row's `data-value`: the option's value as a string, `""` for the none row. */
  value: string;
  /** The row's `data-name`: the option's label hook. */
  name: string;
  /** The text the row shows, without its description or hidden hints. */
  label: string;
  /** The row's description, or `null` when it has none. */
  description: string | null;
  /** Whether it is an ordinary option, the none row, the create row or a group action. */
  kind: "option" | "none" | "create" | "action";
  selected: boolean;
  disabled: boolean;
  /** Whether keyboard navigation is on this row. */
  active: boolean;
  /** The icon the row draws before its label, or `null`. A glyph counts by the icon inside it. */
  icon: string | null;
  /** The icon that marks the row when it is held, or `null` when rows show a pair, such as a checkbox, or nothing. */
  markerIcon: string | null;
  /** Whether the row is a held value that can't be removed. */
  locked: boolean;
  /** The row's `aria-posinset`, or `null` when it has none. */
  position: number | null;
  /** The row's `aria-setsize`, or `null` when it has none. */
  setSize: number | null;
}

/** What a test reads from one held chip. */
export interface DSelectChipRead {
  /** The chip's `data-value`. */
  value: string;
  /** The chip's `data-name`. */
  name: string;
  /** The text the chip shows. */
  label: string;
  /** Whether the chip can't be removed. */
  locked: boolean;
}

/** Narrows an identifier lookup to one part of the page, such as a row or a modal. */
export interface DSelectScope {
  /** A selector matching exactly one element, or the element itself. */
  within?: string | HTMLElement;
}

/** Resolves a select root and its in-place or potentially portaled options. */
export default class DSelectDOM {
  /**
   * Resolves the select an identifier names. A select's root carries its `@identifier` as
   * `data-identifier`.
   *
   * @param identifier - The `@identifier` the call site passes.
   * @param scope - Where to look, when the same call site renders more than once.
   * @returns The resolved select.
   */
  static byIdentifier(
    identifier: string,
    scope: DSelectScope = {}
  ): DSelectDOM {
    const description = `identifier "${identifier}"${
      scope.within == null
        ? ""
        : ` within ${DSelectDOM.#describe(scope.within)}`
    }`;
    const element = () =>
      DSelectDOM.#single(
        Array.from(
          DSelectDOM.#scopeElement(scope.within).querySelectorAll<HTMLElement>(
            `.d-select[data-identifier="${CSS.escape(identifier)}"]`
          )
        ),
        description
      );
    return new DSelectDOM({ root: element, description });
  }

  /**
   * The name of an icon, or of the first icon inside a glyph, read from its `d-icon-<name>` class.
   *
   * @param element - An icon, a glyph that holds one, or `null`.
   * @returns The icon's name, or `null` for an image or for no element.
   */
  static iconName(element: Element | null): string | null {
    const icon = element?.matches(".d-icon")
      ? element
      : element?.querySelector(".d-icon");
    const name = Array.from(icon?.classList ?? []).find((className) =>
      className.startsWith("d-icon-")
    );
    return name ? name.slice("d-icon-".length) : null;
  }

  /**
   * Whether a held chip or row is locked: marked locked, with no remove control a user can still
   * press. A chip shown only for display has no control at all.
   */
  static isLocked(element: Element): boolean {
    const control = element.matches("[role='option']")
      ? element
      : element.querySelector("button");
    return (
      element.classList.contains("--locked") &&
      (!control || control.getAttribute("aria-disabled") === "true")
    );
  }

  /** Reads an element's opening tag, so a failure says which element it was given. */
  static #describe(target: string | HTMLElement): string {
    return typeof target === "string"
      ? target
      : target.outerHTML.split(">")[0] + ">";
  }

  /** Resolves a scope to one element, failing on none or several. */
  static #scopeElement(within: string | HTMLElement | undefined): ParentNode {
    if (within == null) {
      return document;
    }
    if (typeof within !== "string") {
      return within;
    }
    const matches = findAll(within);
    if (matches.length !== 1) {
      throw new Error(
        `DSelect scope ${within} matches ${matches.length} elements; it needs exactly one`
      );
    }
    return matches[0];
  }

  /** Takes the one select a lookup found, failing loudly on none or several. */
  static #single(roots: HTMLElement[], description: string): HTMLElement {
    const unique = [...new Set(roots)];
    if (unique.length === 0) {
      throw new Error(`DSelect ${description} was not found`);
    }
    if (unique.length > 1) {
      throw new Error(
        `DSelect ${description} matches ${unique.length} selects; narrow it to one`
      );
    }
    return unique[0];
  }

  /** The held items under `surface` matching `selector`; loading placeholders carry no value. */
  static #held(surface: HTMLElement | null, selector: string): HTMLElement[] {
    return Array.from(
      surface?.querySelectorAll<HTMLElement>(`${selector}[data-value]`) ?? []
    );
  }

  /** Classifies a row by the modifier the engine puts on it. */
  static #kind(row: HTMLElement): DSelectOptionRead["kind"] {
    if (row.classList.contains("--none")) {
      return "none";
    }
    if (row.classList.contains("--create")) {
      return "create";
    }
    if (
      row.classList.contains("--action-header") ||
      row.classList.contains("--action-footer")
    ) {
      return "action";
    }
    return "option";
  }

  /** The row's own text, leaving out its description and the parts hidden from it. */
  static #label(row: HTMLElement): string {
    const copy = row.cloneNode(true) as HTMLElement;
    copy
      .querySelectorAll(
        '.d-select__option-description, .d-select__option-locked-hint, [aria-hidden="true"], svg'
      )
      .forEach((part) => part.remove());
    return DSelectDOM.#text(copy);
  }

  /** An element's text without its hidden parts, as it shows on screen. */
  static #shownText(element: Element): string {
    const copy = element.cloneNode(true) as Element;
    copy.querySelectorAll("[hidden]").forEach((part) => part.remove());
    return DSelectDOM.#text(copy);
  }

  /** Collapses an element's text the way it reads on screen. */
  static #text(element: Element): string {
    return (element.textContent ?? "").replace(/\s+/g, " ").trim();
  }

  /** Selector or element description used in diagnostics. */
  readonly description: string;

  #resolve: () => HTMLElement;

  /**
   * Accepts a selector, a trigger root or any element inside it, or a driver. A selector must
   * lead to exactly one select, so a test never acts on a select it didn't mean.
   */
  constructor(target: DSelectTarget = ".d-select", description?: string) {
    if (typeof target === "string") {
      const named = description ?? target;
      this.description = named;
      // Looked up on every use, so a driver kept across a re-render finds the new root.
      this.#resolve = () =>
        DSelectDOM.#single(
          findAll(target)
            .map((element) => element.closest<HTMLElement>(".d-select"))
            .filter((root): root is HTMLElement => root != null),
          named
        );
    } else if (target instanceof HTMLElement) {
      this.description = description ?? DSelectDOM.#describe(target);
      const root = DSelectDOM.#single(
        [target.closest<HTMLElement>(".d-select")].filter(
          (found): found is HTMLElement => found != null
        ),
        this.description
      );
      this.#resolve = () => root;
    } else {
      this.description = description ?? target.description;
      this.#resolve = () => target.root();
    }
    // Fails at once on a target that leads to no select or to several.
    this.#resolve();
  }

  /** The trigger root, including when the supplied selector targets its input. */
  get root(): HTMLElement {
    return this.#resolve();
  }

  /** Whether this root is a persistent list rather than an overlay trigger. */
  get isList(): boolean {
    return this.root.classList.contains("--list");
  }

  /** Static selects use the trigger itself as their keyboard controller. */
  get controller(): HTMLElement {
    return this.filter ?? this.root;
  }

  /** Mobile and button variants keep their query input inside the panel. */
  get filter(): HTMLInputElement | null {
    return (
      this.root.querySelector<HTMLInputElement>(".d-select__input") ??
      this.panel?.querySelector<HTMLInputElement>(".d-select__filter") ??
      null
    );
  }

  /** Whether the select holds several values; a list says so on its listbox. */
  get isMultiple(): boolean {
    if (this.isList) {
      return this.listbox?.getAttribute("aria-multiselectable") === "true";
    }
    return this.root.classList.contains("--multiple");
  }

  /** The open panel's listbox, or `null` when the select is closed or shows no rows to pick. */
  get listbox(): HTMLElement | null {
    return this.panel?.querySelector<HTMLElement>('[role="listbox"]') ?? null;
  }

  /** Resolves the linked panel independently of whether it contains a listbox. */
  get panel(): HTMLElement | null {
    if (this.isList) {
      return this.root;
    }
    const id = this.root.dataset.selectId;
    return id
      ? this.root.ownerDocument.querySelector<HTMLElement>(
          `.d-select__panel[data-select-id="${CSS.escape(id)}"]`
        )
      : null;
  }

  /** The combobox's accessible name, as assistive technology computes it. */
  get accessibleName(): string {
    return accessibleName(this.namedControl);
  }

  /**
   * The element that carries the select's role and accessible name: the combobox, or a button
   * select's trigger. Falls back to the search field, then the root.
   */
  get namedControl(): HTMLElement {
    if (this.root.getAttribute("role") === "combobox") {
      return this.root;
    }
    return (
      this.root.querySelector<HTMLElement>('[role="combobox"]') ??
      this.filter ??
      this.root
    );
  }

  /** The search field's placeholder, or the trigger's placeholder text. */
  get placeholder(): string {
    const input =
      this.root.querySelector<HTMLInputElement>(".d-select__input") ??
      this.root.querySelector<HTMLInputElement>(".d-select__filter");
    if (input) {
      return input.placeholder;
    }
    return (
      this.root.querySelector(".d-select__placeholder")?.textContent?.trim() ??
      ""
    );
  }

  /** The text in the search field, `""` when there is none. */
  get query(): string {
    return this.filter?.value ?? "";
  }

  /** The caption the trigger shows before the held value, or `null` when it shows none. */
  get caption(): string | null {
    const caption = this.root.querySelector(".d-select__caption");
    return caption ? DSelectDOM.#text(caption) : null;
  }

  /** The trigger's caret, or `null` when it shows none, such as while a value loads. */
  get caret(): Element | null {
    return this.root.querySelector(".d-select__caret");
  }

  /** The trigger's clear button, or `null` when it shows none. */
  get clearButton(): HTMLElement | null {
    return this.root.querySelector(".d-select__clear");
  }

  /**
   * The icon the trigger shows before its label: the select's own icon, or else the held option's
   * icon or glyph. Chips draw their own icons, which don't count.
   */
  get icon(): Element | null {
    return (
      this.root.querySelector(".d-select__leading-icon") ??
      Array.from(
        this.root.querySelectorAll(
          ".d-select__selection-icon, .d-select__glyph"
        )
      ).find((icon) => !icon.closest(".d-select__chip")) ??
      null
    );
  }

  /**
   * The element that shows the held label: a typeahead's input, or the trigger's value or
   * placeholder. A `:selection` block's label shows beside a typeahead's input until it is focused.
   */
  get labelElement(): Element | null {
    const input = this.root.querySelector(".d-select__input");
    if (input && !this.root.querySelector(".d-select__presentation")) {
      return input;
    }
    return this.root.querySelector(
      ".d-select__value, .d-select__presentation, .d-select__placeholder"
    );
  }

  /** Whether an update is running, which the trigger shows. A list shows none, so it throws. */
  get updatePending(): boolean {
    if (this.isList) {
      throw new Error(
        `DSelect ${this.description} is a list, which shows no pending update`
      );
    }
    return this.root.getAttribute("aria-busy") === "true";
  }

  /** The count shown for the chips the select hides, such as `+2`, or `null` when it hides none. */
  get moreChips(): string | null {
    const count =
      this.root.querySelector(".d-select__chips-more") ??
      this.panel?.querySelector(".d-select__chips-more");
    return count ? DSelectDOM.#text(count) : null;
  }

  /** The open list's footer, or `null`. */
  get footer(): Element | null {
    return this.panel?.querySelector(".d-select__footer") ?? null;
  }

  /** The open list's header, or `null`. */
  get listHeader(): Element | null {
    return this.panel?.querySelector(".d-select__list-header") ?? null;
  }

  /** The list of placeholder rows that stands in for the results while they load, or `null`. */
  get loadingList(): Element | null {
    return this.panel?.querySelector(".d-select__listbox.--loading") ?? null;
  }

  /** Returns only options belonging to this select, excluding section headings. */
  options(panel: HTMLElement): HTMLElement[] {
    return Array.from(
      panel.querySelectorAll<HTMLElement>('[role="option"][data-value]')
    );
  }

  /**
   * Whether a windowed list leaves some of its rows unmounted: its sizer counts more items than
   * it holds rows.
   */
  leavesRowsUnmounted(panel: HTMLElement): boolean {
    const sizer = panel.querySelector<HTMLElement>(".d-virtual-list__sizer");
    if (!sizer) {
      return false;
    }
    const mounted = sizer.querySelectorAll(":scope > [data-index]").length;
    return mounted < Number(sizer.dataset.itemCount ?? 0);
  }

  /**
   * Finds the element of the held chip with this value, on the surface that shows held values.
   *
   * @param value - The chip's value.
   * @returns The chip's element.
   */
  chipElement(value: unknown): HTMLElement {
    const chip = this.heldChips().find(
      (element) => element.dataset.value === String(value)
    );
    if (!chip) {
      throw new Error(
        `DSelect ${this.description} holds no chip with value ${String(value)}`
      );
    }
    return chip;
  }

  /**
   * Finds the held chips' elements on the surface that shows them. That is the open panel's field
   * or strip when the select keeps them there, and otherwise the trigger or the list.
   *
   * @returns The chips' elements, in the order they are shown.
   */
  heldChips(): HTMLElement[] {
    const panel = this.panel;
    switch (panel && this.root.dataset.selectionRemoval) {
      case "strip":
        return DSelectDOM.#held(panel, ".d-select__strip-item");
      case "panel-chips":
        return DSelectDOM.#held(
          panel,
          ".d-select__chips.--field .d-select__chip"
        );
      default:
        return DSelectDOM.#held(this.root, ".d-select__chip");
    }
  }

  /** Reads the held chips, in the order they are shown. */
  readChips(): DSelectChipRead[] {
    return this.heldChips().map((chip) => ({
      value: chip.dataset.value ?? "",
      name: chip.dataset.name ?? "",
      label: DSelectDOM.#text(
        chip.querySelector(".d-select__chip-label, .d-select__strip-label") ??
          chip
      ),
      locked: DSelectDOM.isLocked(chip),
    }));
  }

  /**
   * The open list's option values in order, with `null` for each divider. A divider only sits
   * between two options, so its neighbours in this list are the rows around it.
   */
  dividedValues(panel: HTMLElement): (string | null)[] {
    return Array.from(
      panel.querySelectorAll<HTMLElement>(
        '[role="option"][data-value], .d-select__divider'
      )
    ).map((row) =>
      row.classList.contains("d-select__divider")
        ? null
        : (row.dataset.value ?? "")
    );
  }

  /** The text each group header of the open list shows, in order. Requires an open select. */
  groupHeaders(): string[] {
    return Array.from(
      this.openPanel().querySelectorAll(".d-select__group-header")
    ).map((header) => DSelectDOM.#shownText(header));
  }

  /**
   * The text the open list shows for a message, or `null` when it shows none. An error's text
   * leaves out its retry button. Requires an open select.
   */
  message(kind: DSelectMessageKind): string | null {
    if (!Object.hasOwn(MESSAGES, kind)) {
      throw new Error(
        `DSelect ${this.description}: unknown message kind ${String(kind)}`
      );
    }
    const element = this.openPanel().querySelector(MESSAGES[kind]);
    if (!element) {
      return null;
    }
    return DSelectDOM.#text(
      element.querySelector(".d-select__error-message") ?? element
    );
  }

  /** The open panel, or for a list the list itself. Fails on a closed select. */
  openPanel(): HTMLElement {
    const panel = this.panel;
    if (!panel) {
      throw new Error(
        `DSelect ${this.description} is closed; open it before reading its options`
      );
    }
    return panel;
  }

  /** A listed row's description, or `null` when it has none. */
  optionDescription(row: Element): Element | null {
    return row.querySelector(".d-select__option-description");
  }

  /** The icon or glyph a listed row draws before its label, or `null` when it draws none. */
  optionIcon(row: Element): Element | null {
    return row.querySelector(".d-select__option-icon, .d-select__glyph");
  }

  /** The listed row for `value`. Requires an open select, and fails when no row has it. */
  optionElement(value: unknown): HTMLElement {
    const row = this.options(this.openPanel()).find(
      (option) => option.dataset.value === String(value)
    );
    if (!row) {
      throw new Error(
        `DSelect ${this.description} lists no option with value ${String(value)}`
      );
    }
    return row;
  }

  /** The row that creates a value from the search, or `null` when none is listed. */
  createOption(): HTMLElement | null {
    return (
      this.options(this.openPanel()).find(
        (row) => DSelectDOM.#kind(row) === "create"
      ) ?? null
    );
  }

  /**
   * Reads the listed rows of the open panel, in order.
   *
   * @returns One entry per row.
   * @throws When the select is closed, since a closed select lists nothing.
   */
  readOptions(): DSelectOptionRead[] {
    return this.options(this.openPanel()).map((row) => {
      const position = row.getAttribute("aria-posinset");
      const setSize = row.getAttribute("aria-setsize");
      const description = row.querySelector(".d-select__option-description");
      return {
        value: row.dataset.value ?? "",
        name: row.dataset.name ?? "",
        label: DSelectDOM.#label(row),
        description: description ? DSelectDOM.#text(description) : null,
        kind: DSelectDOM.#kind(row),
        selected: row.getAttribute("aria-selected") === "true",
        disabled: row.getAttribute("aria-disabled") === "true",
        active: row.classList.contains("--active"),
        icon: DSelectDOM.iconName(this.optionIcon(row)),
        markerIcon: DSelectDOM.iconName(
          row.querySelector("svg.d-select__option-marker")
        ),
        locked: row.classList.contains("--locked"),
        position: position == null ? null : Number(position),
        setSize: setSize == null ? null : Number(setSize),
      };
    });
  }
}
