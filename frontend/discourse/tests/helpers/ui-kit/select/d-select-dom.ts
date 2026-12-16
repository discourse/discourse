import { findAll } from "@ember/test-helpers";
import { computeAccessibleName } from "dom-accessibility-api";

/**
 * What a test can point a select helper at: a selector, the select's root or any element inside
 * it, or a driver that already resolved one.
 */
export type DSelectTarget =
  | string
  | HTMLElement
  | { element(): HTMLElement; readonly description: string };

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
    const within = DSelectDOM.#scopeElement(scope.within);
    const description = `identifier "${identifier}"${
      scope.within == null
        ? ""
        : ` within ${DSelectDOM.#describe(scope.within)}`
    }`;
    const roots = Array.from(
      within.querySelectorAll<HTMLElement>(
        `.d-select[data-identifier="${CSS.escape(identifier)}"]`
      )
    );
    return new DSelectDOM(DSelectDOM.#single(roots, description), description);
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

  /** Collapses an element's text the way it reads on screen. */
  static #text(element: Element): string {
    return (element.textContent ?? "").replace(/\s+/g, " ").trim();
  }

  /** Selector or element description used in diagnostics. */
  readonly description: string;

  /** The trigger root, including when the supplied selector targets its input. */
  readonly root: HTMLElement;

  /**
   * Accepts a selector, a trigger root or any element inside it, or a driver. A selector must
   * lead to exactly one select, so a test never acts on a select it didn't mean.
   */
  constructor(target: DSelectTarget = ".d-select", description?: string) {
    if (typeof target === "string") {
      this.description = description ?? target;
      const roots = findAll(target)
        .map((element) => element.closest<HTMLElement>(".d-select"))
        .filter((root): root is HTMLElement => root != null);
      this.root = DSelectDOM.#single(roots, this.description);
    } else if (target instanceof HTMLElement) {
      this.description = description ?? DSelectDOM.#describe(target);
      this.root = DSelectDOM.#single(
        [target.closest<HTMLElement>(".d-select")].filter(
          (root): root is HTMLElement => root != null
        ),
        this.description
      );
    } else {
      this.description = description ?? target.description;
      this.root = target.element();
    }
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
    return computeAccessibleName(this.combobox);
  }

  /** The element that carries the select's combobox role and accessible name. */
  get combobox(): HTMLElement {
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

  /** Returns only options belonging to this select, excluding section headings. */
  options(panel: HTMLElement): HTMLElement[] {
    return Array.from(
      panel.querySelectorAll<HTMLElement>('[role="option"][data-value]')
    );
  }

  /**
   * Reads the held chips, in the order they are shown: the open panel's field or strip when the
   * select keeps them there, otherwise the trigger's (or the list's) own chips.
   */
  readChips(): DSelectChipRead[] {
    const panel = this.panel;
    let chips: HTMLElement[];
    switch (panel && this.root.dataset.selectionRemoval) {
      case "strip":
        chips = DSelectDOM.#held(panel, ".d-select__strip-item");
        break;
      case "panel-chips":
        chips = DSelectDOM.#held(
          panel,
          ".d-select__chips.--field .d-select__chip"
        );
        break;
      default:
        chips = DSelectDOM.#held(this.root, ".d-select__chip");
    }
    return chips.map((chip) => ({
      value: chip.dataset.value ?? "",
      name: chip.dataset.name ?? "",
      label: DSelectDOM.#text(
        chip.querySelector(".d-select__chip-label, .d-select__strip-label") ??
          chip
      ),
      locked: chip.classList.contains("--locked"),
    }));
  }

  /**
   * Reads the listed rows of the open panel, in order.
   *
   * @returns One entry per row.
   * @throws When the select is closed, since a closed select lists nothing.
   */
  readOptions(): DSelectOptionRead[] {
    const panel = this.panel;
    if (!panel) {
      throw new Error(
        `DSelect ${this.description} is closed; open it before reading its options`
      );
    }
    return this.options(panel).map((row) => {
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
        locked: row.classList.contains("--locked"),
        position: position == null ? null : Number(position),
        setSize: setSize == null ? null : Number(setSize),
      };
    });
  }
}
