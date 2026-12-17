import QUnit from "qunit";
import DSelectDOM, {
  type DSelectMessageKind,
  type DSelectTarget,
} from "discourse/tests/helpers/ui-kit/select/d-select-dom";

/** Checks DSelect's public DOM hooks without opening or otherwise changing it. */
export class DSelectAssertions {
  readonly context: Assert;
  #dom: DSelectDOM;

  /** Uses the caller's assertion context so each check records exactly one result. */
  constructor(target: DSelectTarget, context: Assert) {
    this.context = context;
    this.#dom = new DSelectDOM(target);
  }

  /** The combobox's `aria-expanded`, or `null` for a list, which has none. */
  get #expanded(): string | null {
    return this.#dom.namedControl.getAttribute("aria-expanded");
  }

  /** Whether the control a user would reach is disabled: a typeahead's input, or the root. */
  get #disabled(): boolean {
    const root = this.#dom.root;
    const input = root.querySelector<HTMLInputElement>(".d-select__input");
    return input
      ? input.disabled
      : root.getAttribute("aria-disabled") === "true";
  }

  /** The values of the held chips that can't be removed. */
  get #lockedValues(): string[] {
    return this.#dom
      .readChips()
      .filter((chip) => chip.locked)
      .map((chip) => chip.value);
  }

  /** Checks the combobox's accessible name, as assistive technology computes it. */
  hasAccessibleName(name: string, message?: string): this {
    this.context.strictEqual(
      this.#dom.accessibleName,
      name,
      this.#message(`has accessible name ${name}`, message)
    );
    return this;
  }

  /** Checks which row keyboard navigation is on, by value. */
  hasActiveOption(value: unknown, message?: string): this {
    this.#withPanel(() => {
      const active = this.#dom
        .readOptions()
        .filter((option) => option.active)
        .map((option) => option.value);
      this.context.deepEqual(
        active,
        [String(value)],
        this.#message(`has active option ${String(value)}`, message)
      );
    }, message);
    return this;
  }

  /** Checks the caption the trigger shows before the held value. */
  hasCaption(text: string, message?: string): this {
    const shown = this.#dom.caption;
    this.context.pushResult({
      result: shown === text,
      actual: shown,
      expected: text,
      message: this.#message("has caption", message),
    });
    return this;
  }

  /** Checks the trigger shows a caret, with this icon when given. */
  hasCaret(icon?: string, message?: string): this {
    const caret = this.#dom.caret;
    const shown = DSelectDOM.iconName(caret);
    this.context.pushResult({
      result: caret !== null && (icon === undefined || shown === icon),
      actual: caret ? shown : "no caret",
      expected: icon ?? "a caret",
      message: this.#message(`has a caret${icon ? ` ${icon}` : ""}`, message),
    });
    return this;
  }

  /** Checks a held chip has this value. */
  hasChip(value: unknown, message?: string): this {
    this.#chip("value", value, true, message);
    return this;
  }

  /** Checks a held chip carries this name, the label hook each chip carries. */
  hasChipName(name: string, message?: string): this {
    this.#chip("name", name, true, message);
    return this;
  }

  /** Compares the held chips' names, the label hook each chip carries, in order. */
  hasChipNames(names: readonly string[], message?: string): this {
    this.context.deepEqual(
      this.#dom.readChips().map((chip) => chip.name),
      [...names],
      this.#message("has chip names in order", message)
    );
    return this;
  }

  /** Compares the held chips' values, in order, with expected values stringified. */
  hasChips(values: readonly unknown[], message?: string): this {
    this.context.deepEqual(
      this.#dom.readChips().map((chip) => chip.value),
      values.map(String),
      this.#message("has chips in order", message)
    );
    return this;
  }

  /** Checks for a clear button inside this trigger. */
  hasClear(message?: string): this {
    this.context
      .dom(this.#dom.root.querySelector(".d-select__clear"))
      .exists(this.#message("has a clear button", message));
    return this;
  }

  /** Checks the open panel offers a create row, optionally for exactly `text`. */
  hasCreateOption(text?: string, message?: string): this {
    this.#kindCheck("create", true, text, message);
    return this;
  }

  /** Checks an option's disabled state in the linked, open panel. */
  hasDisabledOption(value: unknown, message?: string): this {
    this.#option("value", value, message, "aria-disabled");
    return this;
  }

  /** Checks a divider sits right after the listed row for `value`. */
  hasDividerAfter(value: unknown, message?: string): this {
    this.#divider(value, "after", true, message);
    return this;
  }

  /** Checks a divider sits right before the listed row for `value`. */
  hasDividerBefore(value: unknown, message?: string): this {
    this.#divider(value, "before", true, message);
    return this;
  }

  /** Checks the dividers sit right before exactly these rows, in order. */
  hasDividersBefore(values: readonly unknown[], message?: string): this {
    this.#withEveryOption((panel) => {
      const sequence = this.#dom.dividedValues(panel);
      this.context.deepEqual(
        sequence.filter(
          (value, index) => value !== null && sequence[index - 1] === null
        ),
        values.map(String),
        this.#message("has dividers before", message)
      );
    }, message);
    return this;
  }

  /** Checks the open list shows a footer. */
  hasFooter(message?: string): this {
    this.#panelPart(this.#dom.footer, true, "footer", message);
    return this;
  }

  /** Checks the open list's group headers, in order, by the text each one shows. */
  hasGroupHeaders(texts: readonly string[], message?: string): this {
    this.#withEveryOption(() => {
      this.context.deepEqual(
        this.#dom.groupHeaders(),
        [...texts],
        this.#message("has group headers in order", message)
      );
    }, message);
    return this;
  }

  /**
   * Checks the icon the trigger shows before its label: the select's own icon, or else the held
   * option's icon or glyph. A glyph counts by the icon inside it, and chips' icons don't count.
   */
  hasIcon(icon: string, message?: string): this {
    const shown = DSelectDOM.iconName(this.#dom.icon);
    this.context.pushResult({
      result: shown === icon,
      actual: shown,
      expected: icon,
      message: this.#message(`has icon ${icon}`, message),
    });
    return this;
  }

  /**
   * Checks the held label: the text a typeahead's input or the trigger shows. Fails on a
   * multi-select, which holds chips.
   */
  hasLabel(text: string, message?: string): this {
    if (this.#dom.isMultiple) {
      this.context.pushResult({
        result: false,
        actual: "a multi-select",
        expected: "one held label",
        message: this.#message(
          `holds chips, not one label; check them with hasChips${message ? `: ${message}` : ""}`
        ),
      });
      return this;
    }
    const label = this.#dom.labelElement ?? this.#dom.root;
    const description = this.#message(`has label ${text}`, message);
    if (label instanceof HTMLInputElement) {
      this.context.dom(label).hasValue(text, description);
    } else {
      this.context.dom(label).hasText(text, description);
    }
    return this;
  }

  /** Checks the open panel shows a listbox, not only an empty or loading state. */
  hasListbox(message?: string): this {
    this.context
      .dom(this.#dom.listbox)
      .exists(this.#message("has a listbox", message));
    return this;
  }

  /** Checks the open list shows a header. */
  hasListHeader(message?: string): this {
    this.#panelPart(this.#dom.listHeader, true, "list header", message);
    return this;
  }

  /** Checks the open list shows placeholder rows in place of the results while they load. */
  hasLoadingList(message?: string): this {
    this.#panelPart(this.#dom.loadingList, true, "loading list", message);
    return this;
  }

  /** Checks a held value shows as one that can't be removed, as a chip or strip item. */
  hasLockedValue(value: unknown, message?: string): this {
    this.context.true(
      this.#lockedValues.includes(String(value)),
      this.#message(`has locked value ${String(value)}`, message)
    );
    return this;
  }

  /** Checks the open list shows the `kind` message, with exactly `text` when given. */
  hasMessage(kind: DSelectMessageKind, text?: string, message?: string): this {
    this.#withPanel(() => {
      const shown = this.#dom.message(kind);
      this.context.pushResult({
        result: shown != null && (text == null || shown === text),
        actual: shown,
        expected: text ?? `a ${kind} message`,
        message: this.#message(
          `has ${kind} message${text == null ? "" : ` ${text}`}`,
          message
        ),
      });
    }, message);
    return this;
  }

  /** Checks the count the select shows for the chips it hides, as it reads, such as `+2`. */
  hasMoreChips(text: string, message?: string): this {
    const shown = this.#dom.moreChips;
    this.context.pushResult({
      result: shown === text,
      actual: shown,
      expected: text,
      message: this.#message("has a hidden chip count", message),
    });
    return this;
  }

  /** Checks the held name. Several names match in any order, because names resolve one by one. */
  hasName(name: string | readonly string[], message?: string): this {
    const names = typeof name === "string" ? [name] : [...name];
    const description = this.#message(`has name ${names.join(", ")}`, message);
    if (names.length === 1) {
      this.context
        .dom(this.#dom.root)
        .hasAttribute("data-name", names[0], description);
      return this;
    }
    this.context.deepEqual(
      (this.#dom.root.dataset.name ?? "").split(",").sort(),
      names.sort(),
      description
    );
    return this;
  }

  /** Checks the trigger shows no caption. */
  hasNoCaption(message?: string): this {
    const shown = this.#dom.caption;
    this.context.pushResult({
      result: shown === null,
      actual: shown,
      expected: null,
      message: this.#message("has no caption", message),
    });
    return this;
  }

  /** Checks the trigger shows no caret. */
  hasNoCaret(message?: string): this {
    const caret = this.#dom.caret;
    this.context.pushResult({
      result: caret === null,
      actual: DSelectDOM.iconName(caret),
      expected: null,
      message: this.#message("has no caret", message),
    });
    return this;
  }

  /** Checks no held chip has this value. */
  hasNoChip(value: unknown, message?: string): this {
    this.#chip("value", value, false, message);
    return this;
  }

  /** Checks no held chip carries this name. */
  hasNoChipName(name: string, message?: string): this {
    this.#chip("name", name, false, message);
    return this;
  }

  /** Checks this trigger has no clear button. */
  hasNoClear(message?: string): this {
    this.context
      .dom(this.#dom.root.querySelector(".d-select__clear"))
      .doesNotExist(this.#message("has no clear button", message));
    return this;
  }

  /** Checks the open panel offers no create row. */
  hasNoCreateOption(message?: string): this {
    this.#kindCheck("create", false, undefined, message);
    return this;
  }

  /** Checks no listed row with this value is disabled; an unlisted value passes. */
  hasNoDisabledOption(value: unknown, message?: string): this {
    this.#unmarkedOption("value", value, "aria-disabled", message);
    return this;
  }

  /** Checks no divider sits right after the listed row for `value`. */
  hasNoDividerAfter(value: unknown, message?: string): this {
    this.#divider(value, "after", false, message);
    return this;
  }

  /** Checks no divider sits right before the listed row for `value`. */
  hasNoDividerBefore(value: unknown, message?: string): this {
    this.#divider(value, "before", false, message);
    return this;
  }

  /** Checks the open list draws no divider. */
  hasNoDividers(message?: string): this {
    this.#withEveryOption((panel) => {
      const count = this.#dom
        .dividedValues(panel)
        .filter((value) => value === null).length;
      this.context.pushResult({
        result: count === 0,
        actual: count,
        expected: 0,
        message: this.#message("has no dividers", message),
      });
    }, message);
    return this;
  }

  /** Checks the open list shows no footer. */
  hasNoFooter(message?: string): this {
    this.#panelPart(this.#dom.footer, false, "footer", message);
    return this;
  }

  /** Checks the open list has no group headers. */
  hasNoGroupHeaders(message?: string): this {
    this.#withEveryOption(() => {
      const headers = this.#dom.groupHeaders();
      this.context.pushResult({
        result: headers.length === 0,
        actual: headers,
        expected: [],
        message: this.#message("has no group headers", message),
      });
    }, message);
    return this;
  }

  /** Checks the trigger shows no icon before its label. */
  hasNoIcon(message?: string): this {
    const icon = this.#dom.icon;
    this.context.pushResult({
      result: icon === null,
      actual: DSelectDOM.iconName(icon),
      expected: null,
      message: this.#message("has no icon", message),
    });
    return this;
  }

  /** Checks no listbox shows: the select is closed, or its panel has no rows to pick. */
  hasNoListbox(message?: string): this {
    this.context
      .dom(this.#dom.listbox)
      .doesNotExist(this.#message("has no listbox", message));
    return this;
  }

  /** Checks the open list shows no header. */
  hasNoListHeader(message?: string): this {
    this.#panelPart(this.#dom.listHeader, false, "list header", message);
    return this;
  }

  /** Checks the open list shows its results, or a message, rather than placeholder rows. */
  hasNoLoadingList(message?: string): this {
    this.#panelPart(this.#dom.loadingList, false, "loading list", message);
    return this;
  }

  /** Checks a held value doesn't show as locked. */
  hasNoLockedValue(value: unknown, message?: string): this {
    this.context.false(
      this.#lockedValues.includes(String(value)),
      this.#message(`has no locked value ${String(value)}`, message)
    );
    return this;
  }

  /** Checks the open list shows no `kind` message. */
  hasNoMessage(kind: DSelectMessageKind, message?: string): this {
    this.#withPanel(() => {
      const shown = this.#dom.message(kind);
      this.context.pushResult({
        result: shown == null,
        actual: shown,
        expected: null,
        message: this.#message(`has no ${kind} message`, message),
      });
    }, message);
    return this;
  }

  /** Checks the select hides no chips behind a count. */
  hasNoMoreChips(message?: string): this {
    const shown = this.#dom.moreChips;
    this.context.pushResult({
      result: shown === null,
      actual: shown,
      expected: null,
      message: this.#message("has no hidden chip count", message),
    });
    return this;
  }

  /** Checks the open panel offers the none row, optionally with exactly `label`. */
  hasNoneOption(label?: string, message?: string): this {
    this.#kindCheck("none", true, label, message);
    return this;
  }

  /** Checks the open panel offers no none row. */
  hasNoNoneOption(message?: string): this {
    this.#kindCheck("none", false, undefined, message);
    return this;
  }

  /** Absence checks still require an open panel. */
  hasNoOption(value: unknown, message?: string): this {
    this.#noOption("value", value, message);
    return this;
  }

  /** Checks the listed row with this value has no description. */
  hasNoOptionDescription(value: unknown, message?: string): this {
    this.#description(value, null, message);
    return this;
  }

  /** Checks the listed row with this value draws no icon. */
  hasNoOptionIcon(value: unknown, message?: string): this {
    this.#optionIcon(value, null, message);
    return this;
  }

  /** Checks the open panel lists no row with this label. */
  hasNoOptionName(name: string, message?: string): this {
    this.#noOption("name", name, message);
    return this;
  }

  /** Checks no update is running. Fails on a list, which shows no pending update. */
  hasNoPendingUpdate(message?: string): this {
    this.context.false(
      this.#dom.updatePending,
      this.#message("has no pending update", message)
    );
    return this;
  }

  /** Checks the select has no search field, as a static select or a closed button select. */
  hasNoSearchField(message?: string): this {
    this.context
      .dom(this.#dom.filter)
      .doesNotExist(this.#message("has no search field", message));
    return this;
  }

  /** Checks this row isn't marked selected, or without a value, that no row is. */
  hasNoSelectedOption(value?: unknown, message?: string): this {
    if (value != null) {
      this.#unmarkedOption("value", value, "aria-selected", message);
      return this;
    }
    this.#withEveryOption((panel) => {
      this.context.deepEqual(
        this.#dom
          .options(panel)
          .filter((row) => row.getAttribute("aria-selected") === "true")
          .map((row) => row.dataset.value),
        [],
        this.#message("has no selected option", message)
      );
    }, message);
    return this;
  }

  /** Checks the row with this label isn't marked selected; an unlisted label passes. */
  hasNoSelectedOptionName(name: string, message?: string): this {
    this.#unmarkedOption("name", name, "aria-selected", message);
    return this;
  }

  /** An empty root value hook denotes no held selection. */
  hasNoSelection(message?: string): this {
    this.context
      .dom(this.#dom.root)
      .hasAttribute(
        "data-value",
        "",
        this.#message("has no selection", message)
      );
    return this;
  }

  /** Finds an option by its literal value hook. */
  hasOption(value: unknown, message?: string): this {
    this.#option("value", value, message);
    return this;
  }

  /** Checks the description of the listed row with this value. */
  hasOptionDescription(value: unknown, text: string, message?: string): this {
    this.#description(value, text, message);
    return this;
  }

  /** Checks the icon a listed row draws before its label. A glyph counts by the icon inside it. */
  hasOptionIcon(value: unknown, icon: string, message?: string): this {
    this.#optionIcon(value, icon, message);
    return this;
  }

  /** Compares the open panel's visible row labels, in order. */
  hasOptionLabels(labels: readonly string[], message?: string): this {
    this.#withEveryOption(() => {
      this.context.deepEqual(
        this.#dom.readOptions().map((option) => option.label),
        [...labels],
        this.#message("has option labels in order", message)
      );
    }, message);
    return this;
  }

  /** Finds an option by its literal name hook. */
  hasOptionName(name: string, message?: string): this {
    this.#option("name", name, message);
    return this;
  }

  /** Compares the open panel's row names, the label hook each row carries, in order. */
  hasOptionNames(names: readonly string[], message?: string): this {
    this.#withEveryOption(() => {
      this.context.deepEqual(
        this.#dom.readOptions().map((option) => option.name),
        [...names],
        this.#message("has option names in order", message)
      );
    }, message);
    return this;
  }

  /** Compares the complete rendered option order, with expected values stringified. */
  hasOptions(values: readonly unknown[], message?: string): this {
    this.#withEveryOption((panel) => {
      this.context.deepEqual(
        this.#dom.options(panel).map((option) => option.dataset.value),
        values.map(String),
        this.#message("has options in order", message)
      );
    }, message);
    return this;
  }

  /**
   * Checks an update is running, which the trigger shows with a spinner in place of its caret.
   * Fails on a list, which shows no pending update.
   */
  hasPendingUpdate(message?: string): this {
    this.context.true(
      this.#dom.updatePending,
      this.#message("has a pending update", message)
    );
    return this;
  }

  /** Checks the search field's placeholder, or the trigger's placeholder text. */
  hasPlaceholder(text: string, message?: string): this {
    this.context.strictEqual(
      this.#dom.placeholder,
      text,
      this.#message(`has placeholder ${text}`, message)
    );
    return this;
  }

  /** Checks the select has a search field: a typeahead's input, or an open panel's filter. */
  hasSearchField(message?: string): this {
    this.context
      .dom(this.#dom.filter)
      .exists(this.#message("has a search field", message));
    return this;
  }

  /** Checks an option's selected state in the linked, open panel. */
  hasSelectedOption(value: unknown, message?: string): this {
    this.#option("value", value, message, "aria-selected");
    return this;
  }

  /** Checks the row with this label is marked selected. */
  hasSelectedOptionName(name: string, message?: string): this {
    this.#option("name", name, message, "aria-selected");
    return this;
  }

  /** Reads the held selection's stringified values from the root hook. */
  hasValue(value: unknown, message?: string): this {
    this.context
      .dom(this.#dom.root)
      .hasAttribute(
        "data-value",
        String(value),
        this.#message(`has value ${String(value)}`, message)
      );
    return this;
  }

  /** An unmounted panel denotes a closed select. */
  isClosed(message?: string): this {
    const closed = this.#dom.panel === null && this.#expanded !== "true";
    this.context.pushResult({
      result: closed,
      actual: !closed,
      expected: false,
      message: this.#message("is closed", message),
    });
    return this;
  }

  /** Supports native disabled inputs and control variants' disabled trigger state. */
  isDisabled(message?: string): this {
    this.context.true(this.#disabled, this.#message("is disabled", message));
    return this;
  }

  /** The opposite of `isDisabled`. */
  isEnabled(message?: string): this {
    this.context.false(this.#disabled, this.#message("is enabled", message));
    return this;
  }

  /** Checks the select holds several values. A list says so on its listbox. */
  isMultiple(message?: string): this {
    this.context.true(
      this.#dom.isMultiple,
      this.#message("holds several values", message)
    );
    return this;
  }

  /** A mounted linked panel denotes an open select, including empty states. */
  isOpen(message?: string): this {
    const open = this.#dom.panel !== null && this.#expanded !== "false";
    this.context.pushResult({
      result: open,
      actual: open,
      expected: true,
      message: this.#message("is open", message),
    });
    return this;
  }

  /** The opposite of `isMultiple`. */
  isSingle(message?: string): this {
    this.context.false(
      this.#dom.isMultiple,
      this.#message("holds one value", message)
    );
    return this;
  }

  /** Checks whether a held chip carries this value or name. */
  #chip(
    hook: "value" | "name",
    key: unknown,
    expected: boolean,
    message?: string
  ): void {
    const found = this.#dom
      .readChips()
      .some((chip) => chip[hook] === String(key));
    this.context.pushResult({
      result: found === expected,
      actual: found,
      expected,
      message: this.#message(
        `${expected ? "has" : "has no"} chip with ${hook} ${String(key)}`,
        message
      ),
    });
  }

  /** Checks a listed row's description, where `null` means it has none. */
  #description(value: unknown, text: string | null, message?: string): void {
    const expected = text === null ? "no description" : `description ${text}`;
    this.#withPanel(() => {
      const option = this.#dom
        .readOptions()
        .find((row) => row.value === String(value));
      this.context.pushResult({
        result: option !== undefined && option.description === text,
        actual: option ? option.description : "no such option",
        expected: text,
        message: this.#message(
          `option ${String(value)} has ${expected}`,
          message
        ),
      });
    }, message);
  }

  /**
   * Checks whether a divider sits on one side of a listed row. A row that isn't listed fails both
   * ways, so a check can't pass on the wrong value. It needs every row mounted, because a windowed
   * list can't vouch for a row's neighbour.
   */
  #divider(
    value: unknown,
    side: "before" | "after",
    expected: boolean,
    message?: string
  ): void {
    this.#withEveryOption((panel) => {
      const sequence = this.#dom.dividedValues(panel);
      const index = sequence.indexOf(String(value));
      const neighbour = sequence[side === "before" ? index - 1 : index + 1];
      const found = neighbour === null;
      let actual = `no divider ${side}`;
      if (index === -1) {
        actual = "no such row";
      } else if (found) {
        actual = `a divider ${side}`;
      }
      this.context.pushResult({
        result: index !== -1 && found === expected,
        actual,
        expected: `${expected ? "a" : "no"} divider ${side}`,
        message: this.#message(
          `has ${expected ? "a" : "no"} divider ${side} ${String(value)}`,
          message
        ),
      });
    }, message);
  }

  /** Hook values are compared directly rather than interpolated into CSS selectors. */
  #findOption(
    panel: HTMLElement,
    hook: "value" | "name",
    value: unknown
  ): HTMLElement | null {
    return (
      this.#dom
        .options(panel)
        .find((option) => option.dataset[hook] === String(value)) ?? null
    );
  }

  /** Checks whether the open panel has a row of `kind`, and for a create row its text. */
  #kindCheck(
    kind: "none" | "create",
    expected: boolean,
    text: string | undefined,
    message?: string
  ): void {
    const check = () => {
      const row = this.#dom
        .readOptions()
        .find((option) => option.kind === kind);
      // A create row is known by the text it creates, the none row by its label.
      const shown = kind === "none" ? row?.label : row?.value;
      const found = row != null && (text == null || shown === text);
      const what = `${kind} option${text == null ? "" : ` ${text}`}`;
      this.context.pushResult({
        result: found === expected,
        actual: row ? shown : null,
        expected: expected ? (text ?? kind) : null,
        message: this.#message(
          expected ? `has ${what}` : `has no ${what}`,
          message
        ),
      });
    };
    if (expected) {
      this.#withPanel(check, message);
    } else {
      this.#withEveryOption(check, message);
    }
  }

  /** Even caller-supplied messages retain the select's identity. */
  #message(check: string, message?: string): string {
    return `DSelect ${this.#dom.description}: ${message ?? check}`;
  }

  #noOption(hook: "value" | "name", value: unknown, message?: string): void {
    this.#withEveryOption((panel) => {
      this.context
        .dom(this.#findOption(panel, hook, value))
        .doesNotExist(
          this.#message(`has no option ${hook} ${String(value)}`, message)
        );
    }, message);
  }

  /** Shares existence and ARIA checks while preserving one result per public check. */
  #option(
    hook: "value" | "name",
    value: unknown,
    message?: string,
    attribute?: string
  ): void {
    this.#withPanel((panel) => {
      const option = this.#findOption(panel, hook, value);
      const assertion = this.context.dom(option);
      const description = this.#message(
        `has option ${hook} ${String(value)}${attribute ? ` with ${attribute}="true"` : ""}`,
        message
      );
      if (attribute) {
        assertion.hasAttribute(attribute, "true", description);
      } else {
        assertion.exists(description);
      }
    }, message);
  }

  /** Checks a listed row's icon, where `null` means it draws none. */
  #optionIcon(value: unknown, icon: string | null, message?: string): void {
    const expected = icon === null ? "no icon" : `icon ${icon}`;
    this.#withPanel(() => {
      const option = this.#dom
        .readOptions()
        .find((row) => row.value === String(value));
      this.context.pushResult({
        result: option !== undefined && option.icon === icon,
        actual: option ? option.icon : "no such option",
        expected: icon,
        message: this.#message(
          `option ${String(value)} has ${expected}`,
          message
        ),
      });
    }, message);
  }

  /** Checks an open select shows a part, or doesn't. */
  #panelPart(
    part: Element | null,
    shown: boolean,
    name: string,
    message?: string
  ): void {
    this.#withPanel(() => {
      const dom = this.context.dom(part);
      if (shown) {
        dom.exists(this.#message(`has a ${name}`, message));
      } else {
        dom.doesNotExist(this.#message(`has no ${name}`, message));
      }
    }, message);
  }

  /** Checks the row for `value` isn't marked with `attribute`; an unlisted row passes. */
  #unmarkedOption(
    hook: "value" | "name",
    value: unknown,
    attribute: string,
    message?: string
  ): void {
    this.#withEveryOption((panel) => {
      const marked =
        this.#findOption(panel, hook, value)?.getAttribute(attribute) ===
        "true";
      this.context.false(
        marked,
        this.#message(
          `has no option ${hook} ${String(value)} with ${attribute}="true"`,
          message
        )
      );
    }, message);
  }

  /**
   * Runs a check that needs every row: an absence or the whole list. A windowed list mounts only
   * some of its rows, so the check fails instead until a search narrows the list to what fits.
   */
  #withEveryOption(
    check: (panel: HTMLElement) => void,
    message?: string
  ): void {
    this.#withPanel((panel) => {
      if (this.#dom.leavesRowsUnmounted(panel)) {
        this.context.pushResult({
          result: false,
          actual: "some rows unmounted",
          expected: "every row mounted",
          message: this.#message(
            `lists a windowed set with rows unmounted, so this check can't see them all; search to narrow it first${message ? `: ${message}` : ""}`
          ),
        });
        return;
      }
      check(panel);
    }, message);
  }

  /** Closed selects fail even negative option checks, without changing their state. */
  #withPanel(check: (panel: HTMLElement) => void, message?: string): void {
    const panel = this.#dom.panel;
    if (panel) {
      check(panel);
    } else {
      this.context.pushResult({
        result: false,
        actual: "closed",
        expected: "open",
        message: this.#message(
          `is closed; option checks require an open select${message ? `: ${message}` : ""}`
        ),
      });
    }
  }
}

declare global {
  interface Assert {
    /** Checks the one select a target leads to: a selector, an element or a `dSelect()` driver. */
    dSelect(target?: DSelectTarget): DSelectAssertions;
  }
}

/** Installs the assertions on QUnit's shared assertion context. */
export function setupDSelectAssertions(): void {
  QUnit.assert.dSelect = function (target: DSelectTarget = ".d-select") {
    return new DSelectAssertions(target, this);
  };
}
