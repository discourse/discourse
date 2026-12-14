import { tracked } from "@glimmer/tracking";
import { registerDestructor } from "@ember/destroyable";
import { action } from "@ember/object";
import { cancel, schedule } from "@ember/runloop";
import { modifier } from "ember-modifier";
import helperFn from "discourse/helpers/helper-fn";
import type { CapabilitiesService } from "discourse/services/capabilities";
import type { DRovingFocusApi } from "discourse/ui-kit/modifiers/d-roving-focus";
import type DSelectListPresenter from "discourse/ui-kit/select/-internals/coordinators/d-select-list/presenter";
import { handleFieldKeydown } from "discourse/ui-kit/select/-internals/coordinators/field-keyboard";
import { pressTakesFocus } from "discourse/ui-kit/select/-internals/coordinators/press-target";
import type SelectAnnouncer from "discourse/ui-kit/select/-internals/coordinators/select-announcer";
import type WindowedListCoordinator from "discourse/ui-kit/select/-internals/coordinators/windowed-list-coordinator";
import type SelectEngine from "discourse/ui-kit/select/select-engine";

/** Owns focus and cursor authority for a list that stays mounted while unfocused. */
export default class DSelectListInteraction {
  /** The filter field, once it is in the page. */
  @tracked filterInput: HTMLInputElement | null = null;

  /** Whether focus is inside the list. */
  @tracked focused = false;

  /** The listbox element, once it is in the page. */
  @tracked listboxElement: HTMLElement | null = null;

  /**
   * Whether this focus session moves real focus through the list, decided when focus enters:
   * touch screen readers ignore `aria-activedescendant`.
   */
  @tracked usesDirectFocus = false;

  /** Counts the focus sessions. It goes up each time focus leaves the list. */
  session = 0;

  /** Registers the persistent root and its delegated focus and chip-press handlers. */
  registerRoot = modifier((element: HTMLElement) => {
    this.#root = element;
    element.addEventListener("focusin", this.#handleFocusIn);
    element.addEventListener("focusout", this.#handleFocusOut);
    element.addEventListener("mousedown", this.#handleRootMousedown);
    return () => {
      element.removeEventListener("focusin", this.#handleFocusIn);
      element.removeEventListener("focusout", this.#handleFocusOut);
      element.removeEventListener("mousedown", this.#handleRootMousedown);
    };
  });

  /** Clears surviving cursors after a cap, query or focus transition. */
  watchCursor = helperFn((_named, on) => {
    const canSeed = this.canSeed;
    const check = schedule("afterRender", () => {
      if (!canSeed && !this.#destroyed) {
        this.#clearCursor();
      }
    });
    on.cleanup(() => cancel(check));
  });

  #announcer: SelectAnnouncer;

  #engine: SelectEngine;
  #listbox: WindowedListCoordinator;
  #presenter: DSelectListPresenter;
  #capabilities: Pick<CapabilitiesService, "isTouchScreenReader">;
  #root: HTMLElement | null = null;
  #roving: DRovingFocusApi | null = null;
  #chipRoving: DRovingFocusApi | null = null;
  #focusCheck?: ReturnType<typeof schedule>;
  #destroyed = false;

  /** A modal focuses its first field while it renders, and that render reads this state. */
  #handleFocusIn = (event: FocusEvent): void => {
    const inputFocused = event.target === this.filterInput;
    schedule("afterRender", () => {
      if (this.#destroyed) {
        return;
      }
      const entering = !this.focused;
      if (entering) {
        this.usesDirectFocus = this.#capabilities.isTouchScreenReader;
      }
      this.focused = true;
      // The list is always drawn, so its typing hint mounted before anyone could hear it.
      const hint = this.#root?.querySelector<HTMLElement>(
        ".d-select__type-hint"
      );
      if (entering && hint) {
        this.#announcer.announceTypeHint(hint);
      }
      this._inputFocused = inputFocused;
      if (!this._inputFocused) {
        this.#clearCursor();
      }
    });
  };

  /** Removed chips can report null relatedTarget before their replacement takes focus. */
  #handleFocusOut = (): void => {
    cancel(this.#focusCheck);
    this.#focusCheck = schedule("afterRender", () => {
      if (this.#destroyed || this.#root?.contains(document.activeElement)) {
        return;
      }
      this.focused = false;
      this._inputFocused = false;
      this.session++;
      this.#announcer.cancelPending();
      this.#announcer.releaseSession();
      this.#clearCursor();
    });
  };

  /**
   * Presses on chips, the list's text and its blank space keep focus in this select's search,
   * as option presses do. A press on the search or another control keeps its default.
   */
  #handleRootMousedown = (event: MouseEvent): void => {
    if (
      !pressTakesFocus(event) ||
      (event.target instanceof Element &&
        event.target.closest(".d-select__chip-remove"))
    ) {
      this.preventPointerBlur(event);
    }
  };

  /** Whether the filter field has focus. */
  @tracked _inputFocused = false;

  /**
   * @param options - The select's announcer, engine, listbox and presenter, and the device
   *   capabilities.
   */
  constructor(options: {
    /** The shared announcement owner. */
    announcer: SelectAnnouncer;
    /** The headless selection engine. */
    engine: SelectEngine;
    /** The mounted results coordinator. */
    listbox: WindowedListCoordinator;
    /** Live presentation and lock state. */
    presenter: DSelectListPresenter;
    /** The device's capabilities. */
    capabilities: Pick<CapabilitiesService, "isTouchScreenReader">;
  }) {
    this.#announcer = options.announcer;
    this.#engine = options.engine;
    this.#listbox = options.listbox;
    this.#presenter = options.presenter;
    this.#capabilities = options.capabilities;
    registerDestructor(this, () => {
      this.#destroyed = true;
      cancel(this.#focusCheck);
      this.#announcer.cancelPending();
    });
  }

  /**
   * Whether the list may give an option the cursor by itself. The filter field must have focus,
   * there must be a query or a selected option to activate, and the select can't be full or locked.
   */
  get canSeed(): boolean {
    return (
      this._inputFocused &&
      (this.#engine.filter.length > 0 ||
        this.#presenter.shouldActivateSelected) &&
      !this.#engine.atMaximum &&
      !this.#presenter.isLocked
    );
  }

  /** Rechecks DOM ownership when a deferred announcement fires. */
  canReport(): boolean {
    return this.focused && !!this.#root?.contains(document.activeElement);
  }

  /**
   * Records the filter field.
   *
   * @param element - The filter field.
   */
  @action
  registerFilter(element: HTMLInputElement): void {
    this.filterInput = element;
  }

  /**
   * Records the listbox element.
   *
   * @param element - The listbox, or `null` when it goes away.
   */
  @action
  registerListbox(element: HTMLElement | null): void {
    this.listboxElement = element;
  }

  /**
   * Records the listbox's roving focus controller, and clears the cursor when the list may not seed
   * it.
   *
   * @param api - The controller, or `null` when it goes away.
   */
  @action
  registerRoving(api: DRovingFocusApi | null): void {
    this.#roving = api;
    this.#listbox.registerListboxRoving(api);
    if (!this.canSeed) {
      this.#clearCursor();
    }
  }

  /**
   * Records the chips' roving focus controller.
   *
   * @param api - The controller, or `null` when it goes away.
   */
  @action
  registerChipRoving(api: DRovingFocusApi | null): void {
    this.#chipRoving = api;
  }

  /**
   * Moves focus to a chip.
   *
   * @param index - The chip's position.
   * @returns Whether a chip took focus.
   */
  @action
  focusChip(index: number): boolean {
    return this.#chipRoving?.focusIndex(index) ?? false;
  }

  /** Clears the list's active option. */
  @action
  clearActive(): void {
    this.#clearCursor();
  }

  /**
   * Clears the query on Escape. With no query, the key goes on to the page.
   *
   * @param event - The Escape keydown.
   */
  @action
  handleEscape(event: KeyboardEvent): void {
    if (this.#engine.filter !== "") {
      event.preventDefault();
      this.#engine.setFilter("");
    }
  }

  /** Focuses the filter field without scrolling the page. */
  @action
  focusInput(): void {
    this.filterInput?.focus({ preventScroll: true });
  }

  /**
   * Moves focus from a row to the filter field when the query is below `@minChars`, which is about
   * to remove the list.
   */
  keepFocus(): void {
    if (
      this.#engine.belowMinChars &&
      this.listboxElement?.contains(document.activeElement)
    ) {
      this.focusInput();
    }
  }

  /** Takes ownership before a press; preventing default alone cannot move sibling focus. */
  @action
  preventPointerBlur(event: MouseEvent): void {
    // A screen reader moving real focus keeps it where its own cursor is.
    if (
      event.button !== 0 ||
      this.#presenter.isDisabled ||
      this.usesDirectFocus
    ) {
      return;
    }
    event.preventDefault();
    this.focusInput();
  }

  /**
   * Handles a key in the filter field. With an empty query, Backspace removes the last value and
   * the previous arrow moves to the chips. Enter never submits a form, and while results are
   * still loading it says so. Ignored while composing or when the select is locked.
   *
   * @param event - The keydown.
   */
  @action
  handleInputKeydown(event: KeyboardEvent): void {
    if (event.isComposing || this.#presenter.isLocked) {
      return;
    }
    const input = this.filterInput;
    if (event.target !== input || !input) {
      return;
    }
    handleFieldKeydown(event, {
      engine: this.#engine,
      multiple: this.#engine.multiple,
      locked: false,
      clearActive: () => this.#clearCursor(),
      navigateToSelection: (keyEvent) => {
        if (this.#chipRoving?.focusLast()) {
          keyEvent.preventDefault();
          return true;
        }
        return false;
      },
    });
    if (
      event.key === "Enter" &&
      !input.hasAttribute("aria-activedescendant") &&
      this.#engine.awaitingQueryResults
    ) {
      event.preventDefault();
      event.stopImmediatePropagation();
      this.#announcer.announceStillLoading();
    } else if (event.key === "Enter") {
      // Enter belongs to the list, even with no row to pick, so it never submits a form.
      event.preventDefault();
    }
  }

  #clearCursor(): void {
    this.#roving?.clear();
    this.#listbox.clearCursor();
    this.filterInput?.removeAttribute("aria-activedescendant");
  }
}
