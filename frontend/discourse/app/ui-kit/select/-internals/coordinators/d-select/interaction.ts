import { tracked } from "@glimmer/tracking";
import { registerDestructor } from "@ember/destroyable";
import { action } from "@ember/object";
import { next as nextRunloop, schedule } from "@ember/runloop";
import { waitForPromise } from "@ember/test-waiters";
import type DMenuInstance from "discourse/float-kit/lib/d-menu-instance";
import type { CapabilitiesService } from "discourse/services/capabilities";
import type { DRovingFocusApi } from "discourse/ui-kit/modifiers/d-roving-focus";
import { isTypeAheadKey } from "discourse/ui-kit/modifiers/d-roving-focus/type-ahead";
import DSelectPresenter from "discourse/ui-kit/select/-internals/coordinators/d-select/presenter";
import { handleFieldKeydown } from "discourse/ui-kit/select/-internals/coordinators/field-keyboard";
import { pressTakesFocus } from "discourse/ui-kit/select/-internals/coordinators/press-target";
import SelectAnnouncer from "discourse/ui-kit/select/-internals/coordinators/select-announcer";
import SelectEngine from "discourse/ui-kit/select/select-engine";

/** What opens a select's list by itself. */
export type SelectOpenOn = "insert";

interface DSelectInteractionInit {
  /** The select's engine. */
  engine: SelectEngine;
  /** The select's presenter. */
  presenter: DSelectPresenter;
  /** The select's screen reader announcer. */
  announcer: SelectAnnouncer;
  /** The device capabilities service. */
  capabilities: CapabilitiesService;
  /** Called when the list opens. */
  onShow: () => void;
  /** Called when the list closes. */
  onClose: () => void;
  /** Whether the select holds several values. */
  isMultiple: () => boolean | undefined;
  /** Clears the list's active option. */
  clearActive: () => void;
  /** Holds a letter for the list's type-ahead until the list mounts; false once it has. */
  holdTypeAhead: (key: string) => boolean;
}

/** Opens and closes a `DSelect`'s list, and owns where focus goes and the pointer session. */
export default class DSelectInteraction {
  /**
   * The roving controller: the query input for a typeahead (in the trigger, or in the mobile
   * modal), the panel filter for button, the root for desktop static.
   */
  @tracked filterInput: HTMLElement | null = null;

  /** The open list's listbox element, or `null` while it is closed. */
  @tracked listboxElement: HTMLElement | null = null;

  /** Whether the list is open. */
  @tracked isExpanded = false;

  /**
   * Whether the user is editing the trigger's text, so it shows the query instead of the held
   * value. Cleared with the query.
   */
  @tracked queryActive = false;

  /**
   * Whether the single desktop typeahead's input has focus. A custom `:selection` block shows
   * only while it doesn't, so focusing the field by Tab or by opening reveals the editable label.
   */
  @tracked triggerFocused = false;

  /**
   * Whether this open session moves real focus through the list, decided when it opens: touch
   * screen readers ignore `aria-activedescendant`.
   */
  @tracked usesDirectFocus = false;

  /** Passed as `@untriggers` for typeahead; see the template. */
  emptyTriggers: string[] = [];

  /** Identifies an open session, so a check deferred past a close or reopen can tell. */
  session = 0;

  /** The other query inputs only exist while the list is open. */
  shouldCorrectKeyboardOcclusion = () =>
    this.#capabilities.isIOS && (this.triggerFocused || this.isExpanded);

  #announcer: SelectAnnouncer;

  #capabilities: CapabilitiesService;

  /**
   * Controls for moving focus into the multi-select chip group, registered by the
   * chips' `dRovingFocus` (desktop only). Read imperatively from the keyboard handlers,
   * so a plain field rather than tracked; `null` while unregistered (mobile / single).
   */
  #chipRoving: DRovingFocusApi | null = null;

  /** Independent of the trigger chips, which can mount alongside the strip. */
  #stripRoving: DRovingFocusApi | null = null;

  #stripFocusRequested = false;

  /** The session input; persistent desktop controllers must survive close. */
  #capturedFilter: HTMLElement | null = null;

  /** The session input while its focus waits for a painted frame; see {@link captureFilter}. */
  #pendingFilterFocus: HTMLElement | null = null;

  #engine: SelectEngine;

  #isMultiple: () => boolean | undefined;
  #clearActive: () => void;
  #holdTypeAhead: (key: string) => boolean;

  /** Set by a close request until the menu reports the close or opens again. */
  #closeRequested = false;

  /** The DMenu instance, captured on register so the engine can close the overlay. */
  #menu: DMenuInstance | null = null;

  #onClose: () => void;

  #onShow: () => void;
  #presenter: DSelectPresenter;

  /**
   * True only for the synchronous span of a programmatic focus whose caret is owned by
   * something other than the select-on-focus rule (opening from a pointer, or a label
   * activation), so the query input can tell those from a genuine keyboard focus (Tab-in,
   * which selects the label for replacement).
   */
  #suppressSelectOnFocus = false;

  /**
   * A pointer press anywhere outside the widget ends the interaction: revert a focused
   * custom-selection field to its resting markup and drop DOM focus. Escape and option-select
   * keep focus (and the editable label); a click into another focusable element blurs on its
   * own. The overlay's own close-on-click-outside still fires in parallel.
   */
  #handleOutsidePointerDown = (event: PointerEvent): void => {
    if (!this.triggerFocused) {
      return;
    }
    if (this.#focusEscapedWidget(event.target)) {
      this.triggerFocused = false;
      this.filterInput?.blur();
    }
  };

  /** Remembers eligibility for this open session, independently of the held count. */
  #stripLatched = tracked(false);

  /**
   * @param init - The select's engine, presenter and announcer, the capabilities service, and the
   *   host's callbacks.
   */
  constructor({
    engine,
    presenter,
    announcer,
    capabilities,
    onShow,
    onClose,
    isMultiple,
    clearActive,
    holdTypeAhead,
  }: DSelectInteractionInit) {
    this.#engine = engine;
    this.#presenter = presenter;
    this.#announcer = announcer;
    this.#capabilities = capabilities;
    this.#onShow = onShow;
    this.#onClose = onClose;
    this.#isMultiple = isMultiple;
    this.#clearActive = clearActive;
    this.#holdTypeAhead = holdTypeAhead;
    document.addEventListener(
      "pointerdown",
      this.#handleOutsidePointerDown,
      true
    );
    registerDestructor(this, () =>
      document.removeEventListener(
        "pointerdown",
        this.#handleOutsidePointerDown,
        true
      )
    );
  }

  /**
   * Whether a close was requested and the menu has not finished closing. The menu reports
   * the close later, so a pick's own value change would otherwise reach a list on its way out.
   */
  get isClosing(): boolean {
    return this.#closeRequested;
  }

  /** An empty strip unmounts only after removal has handed focus back. */
  get showSelectionStrip(): boolean {
    return (
      this.#engine.hasValue &&
      (this.#stripLatched.value || this.#presenter.selectionStripEligible)
    );
  }

  /** Latches the strip for this open session. Never call it during render. */
  @action
  latchSelectionStrip(): void {
    if (this.isExpanded && this.#presenter.selectionStripEligible) {
      this.#stripLatched.value = true;
    }
  }

  /**
   * Captures the DMenu instance so the engine can close the overlay on select.
   *
   * @param api - The DMenu instance.
   */
  @action
  registerMenu(api: DMenuInstance): void {
    this.#menu = api;
  }

  /** Opens the list as the trigger appears, once per select. */
  @action
  openOnInsert(
    _trigger: HTMLElement,
    [openOn]: [SelectOpenOn | undefined]
  ): void {
    if (openOn !== "insert") {
      return;
    }
    // The menu registers later in this render, and a dialog around the select takes the focus.
    schedule("afterRender", () => {
      if (!this.#presenter.isLocked) {
        this.focusTarget()?.focus();
        this.#menu?.show();
      }
    });
  }

  /**
   * Moves focus to a trigger chip.
   *
   * @param index - The chip's position.
   * @returns Whether a chip took focus.
   */
  @action
  focusChip(index: number): boolean {
    return this.#chipRoving?.focusIndex(index) ?? false;
  }

  /** Focuses the filter input, if it is still in the page. */
  @action
  focusInput(): void {
    if (this.filterInput?.isConnected) {
      this.filterInput.focus();
    }
  }

  /** Moves focus within the overlay's selection strip, independently of trigger chips. */
  @action
  focusStrip(index: number): boolean {
    return this.#stripRoving?.focusIndex(index) ?? false;
  }

  /** Registers the strip's roving controls; teardown never clears the trigger's group. */
  @action
  registerStripRoving(api: DRovingFocusApi | null): void {
    this.#stripRoving = api;
    if (this.#stripFocusRequested && api) {
      // The menu must register its content before input blur checks containment.
      schedule("afterRender", () => {
        if (
          this.#stripFocusRequested &&
          this.#stripRoving === api &&
          api.focusLast()
        ) {
          this.#stripFocusRequested = false;
        }
      });
    }
  }

  /** Preserves trigger-chip focus; otherwise resolves close focus to the persistent trigger. */
  @action
  focusTarget(): HTMLElement | null {
    const trigger = this.#menu?.triggerElement;
    const active = document.activeElement;
    if (
      this.#presenter.isDesktopTypeahead &&
      active?.classList.contains("d-select__chip-remove") &&
      trigger?.contains(active)
    ) {
      return null;
    }
    const target = this.#presenter.isDesktopTypeahead
      ? trigger?.querySelector<HTMLInputElement>('input[role="combobox"]')
      : trigger;
    return target?.isConnected ? target : null;
  }

  /**
   * Captures the chip group's roving-focus controls so the query input can move focus
   * into the chips (ArrowLeft) and a keyboard removal can restore focus to a neighbor.
   * The modifier passes `null` on teardown.
   *
   * @param api - The roving-focus controls, or `null` on teardown.
   */
  @action
  registerChipRoving(api: DRovingFocusApi | null): void {
    this.#chipRoving = api;
  }

  /**
   * Records the open list's listbox element.
   *
   * @param element - The listbox, or `null` when it goes away.
   */
  @action
  registerListbox(element: HTMLElement | null): void {
    this.listboxElement = element;
  }

  /**
   * Closes an open typeahead when its caret is clicked. A typeahead's trigger otherwise keeps
   * the list open on click, so a click in the input only places the cursor.
   *
   * @param event - The click on the trigger.
   */
  @action
  closeFromCaret(event: MouseEvent): void {
    if (
      !this.isExpanded ||
      !this.#presenter.isTypeahead ||
      !(event.target as Element | null)?.closest(".d-select__caret")
    ) {
      return;
    }
    event.stopPropagation();
    this.closeMenu();
  }

  /**
   * Closes the list on Escape, without the key's default action.
   *
   * @param event - The Escape keydown.
   */
  @action
  escapePanel(event: KeyboardEvent): void {
    event.preventDefault();
    this.closeMenu();
  }

  /**
   * Captures the filter input and focuses it on open. In Safari's popup the focus waits until
   * the list has been painted; see the comment in the body. Everywhere else it focuses at once,
   * and so does Safari in two cases. iOS shows its keyboard only for focus requested during the
   * opening gesture. The mobile modal focuses its first control as it opens, and a later focus
   * would find focus moved and give up.
   */
  @action
  captureFilter(element: HTMLElement): void {
    this.#capturedFilter = element;
    this.filterInput = element;
    if (
      !this.#capabilities.isSafari ||
      this.#capabilities.isIOS ||
      this.#presenter.overlayIsModal
    ) {
      element.focus({ preventScroll: true });
      return;
    }
    this.#pendingFilterFocus = element;
    const focusedAtOpen = document.activeElement;
    // VoiceOver in Safari ignores focus that moves in the same update that renders the list. Its
    // cursor stays on the trigger, so its users never hear the field or the letters they type.
    // It does follow focus that moves after the list has been painted. An animation frame runs
    // just before the next paint, and `next` (a timer) queued from it runs after that paint.
    // `afterRender` still runs before the paint. `waitForPromise` lets tests settle only once
    // the focus has moved.
    waitForPromise(
      new Promise<void>((resolve) =>
        requestAnimationFrame(() => nextRunloop(resolve))
      )
    ).then(() => {
      if (this.#pendingFilterFocus !== element) {
        return;
      }
      this.#pendingFilterFocus = null;
      // Focus moved meanwhile, by Tab or a click, stays where the user sent it.
      if (element.isConnected && document.activeElement === focusedAtOpen) {
        element.focus({ preventScroll: true });
      }
    });
  }

  /**
   * For **desktop** `static` (a select-only combobox), captures the trigger `<div>` root as
   * the roving controller — `aria-activedescendant` is written on it and focus stays on it.
   * Attached to the DMenu root for every variant, so it self-gates: typeahead/multi keep the
   * input as their controller, `button`'s controller is the panel filter, and static in the
   * mobile modal roves the tabindex instead (no controller — DOM focus moves into the listbox).
   * Runs again when the window crosses the modal breakpoint, so a select first drawn narrow
   * still gets its controller once the window widens.
   */
  @action
  registerStaticController(element: HTMLElement): void {
    if (this.#presenter.isStatic && !this.#presenter.overlayIsModal) {
      this.filterInput = element;
    } else if (this.filterInput === element) {
      // The window narrowed to the modal, whose own field takes over once it opens.
      this.filterInput = null;
    }
  }

  /**
   * Captures the desktop typeahead trigger input as the roving controller WITHOUT focusing
   * it — the trigger input is always present (not opened-into like the panel/modal input),
   * so focusing on insert would steal focus on page load.
   */
  @action
  registerTriggerInput(element: HTMLElement): void {
    this.filterInput = element;
  }

  /**
   * DMenu's close hook. It can fire without a state change, so `@onClose` runs only on a real
   * open-to-closed transition.
   */
  @action
  handleClose(): void {
    const wasExpanded = this.isExpanded;
    this.isExpanded = false;
    this.#closeRequested = false;
    this.#stripLatched.value = false;
    this.#stripFocusRequested = false;
    if (this.filterInput === this.#capturedFilter) {
      this.filterInput = null;
    }
    this.#capturedFilter = null;
    this.#pendingFilterFocus = null;
    this.#resetQueryOnClose();
    this.#engine.listHidden();
    this.#announcer.releaseSession();
    if (wasExpanded) {
      this.session++;
      this.#onClose();
    }
  }

  /**
   * DMenu's show hook. It can fire without a state change, so `@onShow` runs only on a real
   * closed-to-open transition; the input still refocuses on every click.
   */
  @action
  handleShow(): void {
    const wasExpanded = this.isExpanded;
    this.isExpanded = true;
    this.#closeRequested = false;
    this.latchSelectionStrip();
    if (this.#presenter.isTypeahead) {
      this.#focusTriggerInput();
    }
    if (!wasExpanded) {
      this.session++;
      this.usesDirectFocus = this.#capabilities.isTouchScreenReader;
      this.#engine.reloadIfContextChanged();
      this.#engine.supersedeUpdate();
      this.#onShow();
    }
  }

  /**
   * Covers Enter that no row takes; active rows use activateElement. An open list owns Enter,
   * so one on a disabled row or an empty list never reaches a form or shortcut around the select.
   */
  @action
  handleControllerKeydown(event: KeyboardEvent): void {
    if (
      event.key !== "Enter" ||
      event.isComposing ||
      event.target !== this.filterInput ||
      !this.isExpanded
    ) {
      return;
    }
    const activeId = this.filterInput?.getAttribute("aria-activedescendant");
    const activeRow = activeId ? document.getElementById(activeId) : null;
    if (
      !activeRow &&
      !this.#presenter.isLocked &&
      this.#engine.awaitingQueryResults
    ) {
      event.preventDefault();
      event.stopImmediatePropagation();
      this.#announcer.announceStillLoading();
      return;
    }
    if (!activeRow || activeRow.getAttribute("aria-disabled") === "true") {
      event.preventDefault();
      event.stopPropagation();
    }
  }

  /** A focusable root opens on Enter, Space or an arrow, and clears on Backspace or Delete. */
  @action
  handleTriggerRootKeydown(event: KeyboardEvent): void {
    if (
      !this.#presenter.triggerTakesFocus ||
      this.#presenter.isLocked ||
      event.isComposing
    ) {
      return;
    }
    // Trigger chips are display-only on these roots. Keep descendant controls, such as
    // the clear button, from inheriting the root's keyboard activation and clear gestures.
    if (event.target !== event.currentTarget) {
      return;
    }
    // A letter opens a static list on its match. The list's type-ahead takes letters once it
    // mounts, so until then they are held for it.
    if (
      this.#presenter.isStatic &&
      event.key !== " " &&
      isTypeAheadKey(event) &&
      this.#holdTypeAhead(event.key)
    ) {
      event.preventDefault();
      this.#menu?.show();
      return;
    }
    // A letter opens a searchable list into its search, starting the search with the letter.
    // Letters typed before the search takes focus join it there.
    if (
      this.#presenter.isPanelSearchable &&
      event.key !== " " &&
      isTypeAheadKey(event)
    ) {
      event.preventDefault();
      this.#engine.noteSearchEdit();
      this.#engine.setFilter(this.#engine.filter + event.key);
      this.#menu?.show();
      return;
    }
    const sideKey = this.#presenter.menuItem
      ? this.#menuItemSideKey(event)
      : null;
    if (this.isExpanded) {
      if (sideKey === "toward-row") {
        event.preventDefault();
        this.closeMenu();
        return;
      }
      // A key pressed before the search field took focus is the field's. Tab and Escape keep
      // their meaning on the trigger.
      const pendingField = this.#pendingFilterFocus;
      if (pendingField && event.key !== "Tab" && event.key !== "Escape") {
        this.#pendingFilterFocus = null;
        event.preventDefault();
        pendingField.focus({ preventScroll: true });
        pendingField.dispatchEvent(new KeyboardEvent(event.type, event));
      }
      return;
    }
    if (
      event.key === "Enter" ||
      event.key === " " ||
      sideKey === "toward-list" ||
      (!this.#presenter.menuItem &&
        (event.key === "ArrowDown" || event.key === "ArrowUp"))
    ) {
      event.preventDefault();
      event.stopPropagation();
      this.#menu?.show();
      return;
    }
    // A root has no text input, so Backspace or Delete clears the selection whatever
    // @clearMode="button" says.
    if (
      this.#engine.hasRemovableValue &&
      (event.key === "Backspace" || event.key === "Delete")
    ) {
      event.preventDefault();
      this.#engine.clear();
    }
  }

  /**
   * Clears the whole selection from the trigger clear control, stopping the click from toggling
   * the overlay, then returns focus to the controller (the query input, or the trigger itself).
   */
  @action
  handleClear(event: MouseEvent): void {
    event.stopPropagation();
    if (this.#presenter.isLocked) {
      return;
    }
    this.#engine.clear();
    this.focusControl();
  }

  /** Focuses the element that controls the list: the query input, or the trigger itself. */
  focusControl(): void {
    const target = this.filterInput?.isConnected
      ? this.filterInput
      : this.focusTarget();
    target?.focus();
  }

  /** Marks the trigger's text as being edited. */
  @action
  beginQuery(): void {
    this.queryActive = true;
  }

  /**
   * Answers a click on the trigger's label sink the way a label answers over a native control.
   *
   * A button trigger whose panel is closed lets the click go on to the root, which opens the
   * panel, as a label activates a native button. VoiceOver in Safari presses a button by clicking
   * the first form control inside it, which is this sink, so this is also how its press opens the
   * list. Everywhere else the click stops short of the root and the control takes focus: a caption
   * puts the user in a field or on a select, not in the list. The caret is placed after the label
   * rather than selecting it: overtype is what a keyboard focus earns, and this is a pointer.
   */
  @action
  focusFromLabel(event: MouseEvent): void {
    if (
      this.#presenter.triggerRootRole === "button" &&
      !this.filterInput?.isConnected
    ) {
      return;
    }
    event.stopPropagation();
    if (this.#presenter.isLocked) {
      return;
    }

    const input = this.filterInput;
    if (!input) {
      this.#menu?.triggerElement?.focus();
      return;
    }

    this.#suppressSelectOnFocus = true;
    input.focus();
    this.#suppressSelectOnFocus = false;

    if (input instanceof HTMLInputElement) {
      const end = input.value.length;
      input.setSelectionRange(end, end);
    }
  }

  /**
   * Whether a focus landing on the query input should select the displayed label (for
   * overtype). True for a genuine keyboard focus; false for a programmatic focus whose caret
   * belongs to the pointer that caused it.
   */
  @action
  shouldSelectOnFocus(): boolean {
    return !this.#suppressSelectOnFocus;
  }

  /**
   * Keeps focus where it is when a press lands on the panel's own text, such as a hint or the
   * empty state, or on its blank space. A press on the panel's search or a button still moves it.
   */
  @action
  preventPanelBlur(event: MouseEvent): void {
    if (!pressTakesFocus(event)) {
      this.preventPointerBlur(event);
    }
  }

  /**
   * Keeps focus on the controller (the query input or the static trigger) when an option is
   * pointer-selected: preventing the `mousedown` default stops it blurring, which would
   * otherwise close a typeahead menu before the option's `click` resolves, and leave a multi
   * popup that stays open with focus on an option instead of where the keyboard was.
   * Non-typeahead lists whose options take real focus (static in the mobile modal, touch
   * screen readers) keep it.
   */
  @action
  preventPointerBlur(event: MouseEvent): void {
    if (this.#presenter.isTypeahead || this.#presenter.usesActiveRoving) {
      event.preventDefault();
    }
  }

  /**
   * Keeps focus in the query input when a press lands elsewhere on the trigger. Otherwise the
   * blur swallows the open. A press on the input keeps the browser's caret placement.
   */
  @action
  preventTriggerBlur(event: MouseEvent): void {
    if (!this.#presenter.isTypeahead || this.#presenter.isLocked) {
      return;
    }

    const input = this.filterInput;
    const target = event.target as Node | null;
    if (input && target && (target === input || input.contains(target))) {
      return;
    }

    event.preventDefault();
  }

  /**
   * Desktop typeahead: focus left the trigger input. Close ONLY when focus genuinely moved
   * to a focusable element OUTSIDE the widget (a Tab-out / click into another field). A
   * `null` relatedTarget (clicking any non-focusable element) is deliberately ignored: an
   * in-trigger click must not close the menu here (the caret closes it through its own
   * click), and a truly-outside non-focusable click is dismissed by close-on-click-outside
   * instead. (Edge: a focus
   * loss with a null relatedTarget and no accompanying pointerdown — Tab into the browser's
   * own UI, a programmatic blur — won't close here; rare and accepted.)
   */
  @action
  handleTriggerBlur(event: FocusEvent): void {
    if (this.#focusEscapedWidget(event.relatedTarget)) {
      this.triggerFocused = false;
      this.#menu?.close({ focusTrigger: false });
    }
  }

  /**
   * Focus entered the trigger input. Reveal the editable label in place of any custom
   * `:selection` resting markup (a locked control never becomes editable, so it keeps its
   * markup). Paired with {@link handleTriggerBlur}, which restores the markup once focus leaves
   * the whole widget.
   */
  @action
  handleTriggerFocus(): void {
    if (!this.#presenter.isLocked) {
      this.triggerFocused = true;
    }
  }

  /**
   * Closes when focus leaves the whole widget, on desktop only. The mobile modal owns its
   * dismissal. Closes without refocusing the trigger, so Tab continues to the next control.
   */
  @action
  handlePanelFocusOut(event: FocusEvent): void {
    if (this.#presenter.overlayIsModal) {
      return;
    }
    if (this.#focusEscapedWidget(event.relatedTarget)) {
      this.triggerFocused = false;
      this.#menu?.close({ focusTrigger: false });
    }
  }

  /**
   * The trigger root lost focus. A panel without a search field leaves focus on the root while it
   * is open, so without this a Shift+Tab off a static select left its panel open. Closes only
   * when focus left the whole widget. A searchable panel takes focus into its field and closes
   * through {@link handlePanelFocusOut}; the typeahead's input and the mobile modal own their
   * dismissal too.
   */
  @action
  handleTriggerRootFocusOut(event: FocusEvent): void {
    if (
      this.#presenter.isTypeahead ||
      this.#presenter.isPanelSearchable ||
      this.#presenter.overlayIsModal
    ) {
      return;
    }
    if (this.#focusEscapedWidget(event.relatedTarget)) {
      this.triggerFocused = false;
      this.#menu?.close({ focusTrigger: false });
    }
  }

  /** The query input's keys: the controller's first, then the field's editing keys. */
  @action
  handleInputKeydown(event: KeyboardEvent): void {
    this.handleControllerKeydown(event);
    handleFieldKeydown(event, {
      engine: this.#engine,
      multiple: this.#isMultiple(),
      locked: this.#presenter.isLocked,
      clearActive: this.#clearActive,
      selectionInField:
        !this.#presenter.isPanelSearchable ||
        this.#presenter.panelListsSelection,
      navigateToSelection: (keyEvent) => this.#navigateToSelection(keyEvent),
    });
  }

  /** Asks DMenu to close, marking the close as requested by the select. */
  closeMenu(): void {
    this.#closeRequested = true;
    this.#menu?.close();
  }

  /**
   * Which way a horizontal arrow points for a menu item, whose list opens beside its row: toward
   * the list (Right, or Left in a right-to-left layout) or back toward the row.
   */
  #menuItemSideKey(event: KeyboardEvent): "toward-list" | "toward-row" | null {
    if (event.key !== "ArrowRight" && event.key !== "ArrowLeft") {
      return null;
    }
    const rtl =
      getComputedStyle(event.currentTarget as HTMLElement).direction === "rtl";
    return (event.key === "ArrowRight") !== rtl ? "toward-list" : "toward-row";
  }

  /**
   * Whether focus moved to an element outside the trigger and the overlay. A null target counts
   * as staying.
   */
  #focusEscapedWidget(next: EventTarget | null): boolean {
    if (!(next instanceof Node)) {
      return false;
    }
    const trigger = this.#menu?.triggerElement;
    const content = this.#menu?.content;
    return !(
      (trigger && trigger.contains(next)) ||
      (content && content.contains(next))
    );
  }

  /**
   * On open, moves focus into the query input so a click anywhere on the trigger (label,
   * caret, gaps — all open the menu via DMenu's trigger-root click) lands the caret in the
   * input on desktop. Null-safe on mobile: the query input lives in the modal and self-
   * focuses via `captureFilter` once it mounts (after this runs).
   */
  #focusTriggerInput(): void {
    this.#suppressSelectOnFocus = true;
    this.filterInput?.focus();
    this.#suppressSelectOnFocus = false;
  }

  /** Keeps compact-strip opening and focus ownership with the overlay host. */
  #navigateToSelection(event: KeyboardEvent): boolean {
    const target =
      this.#presenter.isPanelSearchable || this.#presenter.isMobileTypeahead
        ? "chips"
        : this.#presenter.previousKeyTarget;
    if (target === "strip") {
      event.preventDefault();
      this.#stripFocusRequested = true;
      this.#menu?.show();
      if (this.#stripRoving?.focusLast()) {
        this.#stripFocusRequested = false;
      }
      return true;
    }
    if (target === "chips" && this.#chipRoving?.focusLast()) {
      event.preventDefault();
      return true;
    }
    return false;
  }

  /**
   * Clears the query on every close. A spurious close is harmless because the panel is already
   * shut.
   */
  #resetQueryOnClose(): void {
    this.#engine.setFilter("");
    this.queryActive = false;
  }
}
