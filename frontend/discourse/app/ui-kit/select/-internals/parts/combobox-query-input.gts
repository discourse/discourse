import Component from "@glimmer/component";
import { action } from "@ember/object";
import { guidFor } from "@ember/object/internals";
import didInsert from "@ember/render-modifiers/modifiers/did-insert";
import didUpdate from "@ember/render-modifiers/modifiers/did-update";
import measurePlaceholder from "discourse/ui-kit/select/-internals/modifiers/measure-placeholder";
import type SelectEngine from "discourse/ui-kit/select/select-engine";

interface ComboboxQueryInputSignature {
  /** The query input. */
  Element: HTMLInputElement;
  /** The input's arguments. */
  Args: {
    /** Search fields omit disclosure semantics while their list stays visible. */
    roleMode?: "combobox" | "search";
    /** The headless engine; the input reads/writes only its `filter` (the query). */
    engine: SelectEngine;
    /**
     * The listbox id, wired as `aria-controls`/`aria-owns` while open. Absent while no
     * listbox is rendered, so neither attribute points at a missing element.
     */
    listboxId?: string;
    /** Whether the overlay is open (drives `aria-expanded` and the open guards). */
    expanded: boolean;
    /** The input's accessible name (`aria-label`). */
    label?: string;
    /** Ids of the elements naming the input, used instead of `label`. */
    labelledBy?: string;
    /** The input placeholder; empty omits the attribute. */
    placeholder?: string;
    /** Space-separated ids describing the input, such as a hint or a form's validation message. */
    describedBy?: string;
    /** Publishes the placeholder's width, for a chip row that keeps a long placeholder whole. */
    measurePlaceholder?: boolean;
    /**
     * `"editing"` (the default) shows the query only while editing. `"always"` always shows the
     * engine's filter.
     */
    queryDisplay?: "editing" | "always";
    /** Selected label displayed in the input before query editing begins. */
    displayValue?: string;
    /**
     * Whether a newly shown `@displayValue` is selected for overtype while the field is focused.
     */
    selectLabelOnAppear?: boolean;
    /** Whether the input is displaying the active query. */
    editing?: boolean;
    /**
     * Locks the input: no typing, no open, and out of the tab order (native `disabled`). It also
     * blocks the open and edit paths this component owns (type-to-open, ArrowDown-to-open).
     */
    disabled?: boolean;
    /**
     * Emit `aria-owns` (in addition to `aria-controls`) while open. Needed on desktop,
     * where the listbox is portaled out of the input's subtree; omitted on mobile, where
     * both live inside the same modal.
     */
    ariaOwns?: boolean;
    /** Opens the overlay (wired to the menu's `show`). */
    onOpen?: () => void;
    /** Closes the overlay (Escape) — the parent resets the query on close. */
    onRequestClose?: () => void;
    /** Overrides Escape's close action. Defaults to onRequestClose. */
    onEscape?: (event: KeyboardEvent) => void;
    /** Focus left the input; the parent decides whether that should close the overlay. */
    onBlur?: (event: FocusEvent) => void;
    /** Marks the first edit so the query replaces the selected label. */
    onEdit?: () => void;
    /**
     * Whether a focus should select the displayed label for overtype. Returns false for the
     * programmatic focus fired while opening (so a pointer click keeps its caret position),
     * true for a genuine keyboard focus. Defaults to selecting when not provided.
     */
    shouldSelectOnFocus?: () => boolean;
    /** Captures the input element (fed to `dRovingFocus` as the combobox controller). */
    registerInput: (element: HTMLInputElement) => void;
  };
}

/** Query input shared by typeahead triggers and visible-list search fields. */
export default class ComboboxQueryInput extends Component<ComboboxQueryInputSignature> {
  /** Whether the coming focus is a pointer press's, whose label selection waits for the click. */
  #pointerFocus = false;

  /** The text an IME is composing, which a render meanwhile must not overwrite. */
  #composedText: string | null = null;

  /** Whether a pointer press focused the input, so its click selects the label. */
  #selectOnClick = false;

  /** Whether the input is a combobox. A search field leaves out the disclosure semantics. */
  get isCombobox(): boolean {
    return this.args.roleMode !== "search";
  }

  /** The text in the input: the query while it is edited, otherwise `@displayValue` when given. */
  get value(): string {
    // Read the tracked inputs even while composing, so the value follows them again afterwards.
    const shown =
      this.args.queryDisplay === "always" || this.args.editing
        ? this.args.engine.filter
        : (this.args.displayValue ?? this.args.engine.filter);
    return this.#composedText ?? shown;
  }

  /** `aria-controls` only resolves to a live element while the listbox is rendered. */
  get controlsId(): string | undefined {
    return this.args.roleMode === "search" || this.args.expanded
      ? this.args.listboxId
      : undefined;
  }

  /** `aria-owns` (desktop, cross-portal) only while the listbox is rendered. */
  get ownsId(): string | undefined {
    return this.args.ariaOwns && this.args.expanded
      ? this.args.listboxId
      : undefined;
  }

  /**
   * Repeats the placeholder in the description, because some screen readers drop a placeholder
   * once `aria-describedby` is set.
   */
  get placeholderDescriptionId(): string | undefined {
    return this.args.placeholder && this.#describedByIds.length
      ? `${guidFor(this)}-placeholder`
      : undefined;
  }

  /** An empty name is no name: the caption, or nothing, names the input instead. */
  get labelAttribute(): string | undefined {
    return this.args.labelledBy ? undefined : this.args.label || undefined;
  }

  /** The `placeholder` attribute, left out when empty. */
  get placeholderAttribute(): string | undefined {
    return this.args.placeholder || undefined;
  }

  /** The `aria-describedby` ids: the repeated placeholder first, then `@describedBy`. */
  get describedBy(): string | undefined {
    const ids = [this.placeholderDescriptionId, ...this.#describedByIds].filter(
      Boolean
    );
    return ids.length ? ids.join(" ") : undefined;
  }

  /** The `@describedBy` ids, without the empty tokens a `concat` leaves. */
  get #describedByIds(): string[] {
    return (this.args.describedBy ?? "").split(" ").filter(Boolean);
  }

  /** No typing, no open when disabled. */
  get #locked(): boolean {
    return !!this.args.disabled;
  }

  /**
   * Commits the typed query, except while a composition is in progress.
   *
   * @param event - The input event.
   */
  @action
  handleInput(event: Event): void {
    // Wait for `compositionend` before searching so a half-composed CJK string
    // doesn't filter or open the list mid-composition.
    if ((event as InputEvent).isComposing) {
      this.#composedText = (event.target as HTMLInputElement).value;
      this.args.engine.noteSearchEdit();
      return;
    }
    this.#commitQuery((event.target as HTMLInputElement).value);
  }

  /**
   * Commits the composed query once the composition ends.
   *
   * @param event - The composition end.
   */
  @action
  handleCompositionEnd(event: CompositionEvent): void {
    this.#composedText = null;
    this.#commitQuery((event.target as HTMLInputElement).value);
  }

  /** Notes that the coming focus is a pointer press's. */
  @action
  handlePointerDown(): void {
    this.#pointerFocus = true;
  }

  /**
   * Selects the shown label on the click that focused the input.
   *
   * @param event - The click.
   */
  @action
  handleClick(event: MouseEvent): void {
    // The focusing press selects on click: selecting on focus is undone when the caret is placed.
    if (!this.#selectOnClick) {
      return;
    }
    this.#selectOnClick = false;
    if (this.args.shouldSelectOnFocus?.() ?? true) {
      this.#selectDisplayValue(event.target as HTMLInputElement);
    }
  }

  /**
   * Selects the shown label on keyboard focus. A pointer focus waits for its click.
   *
   * @param event - The focus event.
   */
  @action
  handleFocus(event: FocusEvent): void {
    const pointerFocus = this.#pointerFocus;
    this.#pointerFocus = false;
    if (pointerFocus) {
      this.#selectOnClick = true;
      return;
    }

    if (this.args.shouldSelectOnFocus?.() ?? true) {
      this.#selectDisplayValue(event.target as HTMLInputElement);
    }
  }

  /**
   * Opens the list on ArrowDown or ArrowUp, and handles Escape. Every other key goes on to the
   * list's keyboard handling.
   *
   * @param event - The keydown.
   */
  @action
  handleKeydown(event: KeyboardEvent): void {
    if (event.key === "Tab") {
      return;
    }

    // Mid-composition every key belongs to the IME, so composing a candidate never opens or
    // selects. `dRovingFocus` declines composing keys itself, so this only has to stop the
    // open/select handling below.
    if (event.isComposing) {
      return;
    }

    if (
      !this.args.expanded &&
      (event.key === "ArrowDown" || event.key === "ArrowUp")
    ) {
      event.preventDefault();
      if (!this.#locked) {
        this.args.onOpen?.();
      }
      return;
    }

    if (event.key === "Escape") {
      if (this.args.onEscape) {
        this.args.onEscape(event);
      } else {
        event.preventDefault();
        this.args.onRequestClose?.();
      }
      return;
    }
    // Enter and the arrows (while open) fall through to `dRovingFocus`.
  }

  /**
   * Forgets a pending pointer focus, then calls `@onBlur`.
   *
   * @param event - The focusout.
   */
  @action
  handleFocusout(event: FocusEvent): void {
    // Clear a pointerdown that never produced a focus (e.g. clicking an already-focused
    // input) so the next keyboard focus is not mistaken for a pointer focus, and a press
    // whose click never came.
    this.#pointerFocus = false;
    this.#selectOnClick = false;
    this.args.onBlur?.(event);
  }

  /**
   * Selects the shown label when it appears, if `@selectLabelOnAppear` asks for it.
   *
   * @param element - The input.
   */
  @action
  selectOnDisplayValue(element: HTMLInputElement): void {
    // Any `@displayValue` change; `#selectDisplayValue` holds the focus and editing guards.
    if (this.args.selectLabelOnAppear) {
      this.#selectDisplayValue(element);
    }
  }

  #selectDisplayValue(element: HTMLInputElement): void {
    if (
      !this.args.editing &&
      this.args.displayValue &&
      document.activeElement === element
    ) {
      element.select();
    }
  }

  #commitQuery(value: string): void {
    if (this.#locked) {
      return;
    }
    this.args.onEdit?.();
    this.args.engine.noteSearchEdit();
    // The list is open, or opens below, so it renders this query.
    this.args.engine.setFilter(value, { listShown: true });
    if (!this.args.expanded) {
      this.args.onOpen?.();
    }
  }

  <template>
    <input
      aria-autocomplete="list"
      aria-controls={{this.controlsId}}
      aria-describedby={{this.describedBy}}
      aria-expanded={{if this.isCombobox (if @expanded "true" "false")}}
      aria-haspopup={{if this.isCombobox "listbox"}}
      aria-label={{this.labelAttribute}}
      aria-labelledby={{@labelledBy}}
      aria-owns={{this.ownsId}}
      autocapitalize="off"
      autocomplete="off"
      autocorrect="off"
      class="d-select__input"
      disabled={{@disabled}}
      placeholder={{this.placeholderAttribute}}
      role={{if this.isCombobox "combobox"}}
      spellcheck="false"
      type={{if this.isCombobox "text" "search"}}
      value={{this.value}}
      ...attributes
      {{on "input" this.handleInput}}
      {{on "compositionend" this.handleCompositionEnd}}
      {{on "keydown" this.handleKeydown}}
      {{! pointerdown is required: it must flag the pointer press before the native focus
        fires between pointerdown and pointerup, so the focus handler can skip the select. }}
      {{! eslint-disable-next-line ember/template-no-pointer-down-event-binding }}
      {{on "pointerdown" this.handlePointerDown}}
      {{on "focus" this.handleFocus}}
      {{on "click" this.handleClick}}
      {{on "focusout" this.handleFocusout}}
      {{didInsert @registerInput}}
      {{didUpdate this.selectOnDisplayValue @displayValue}}
      {{(if
        @measurePlaceholder
        (modifier measurePlaceholder this.placeholderAttribute)
      )}}
    />
    {{#if this.placeholderDescriptionId}}
      <span class="sr-only" id={{this.placeholderDescriptionId}}>
        {{~@placeholder~}}
      </span>
    {{/if}}
  </template>
}
