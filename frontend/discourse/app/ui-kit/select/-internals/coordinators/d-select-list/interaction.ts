import { tracked } from "@glimmer/tracking";
import { registerDestructor } from "@ember/destroyable";
import { action } from "@ember/object";
import { cancel, schedule } from "@ember/runloop";
import { modifier } from "ember-modifier";
import type { CapabilitiesService } from "discourse/services/capabilities";
import type { DRovingFocusApi } from "discourse/ui-kit/modifiers/d-roving-focus";
import type DSelectListPresenter from "discourse/ui-kit/select/-internals/coordinators/d-select-list/presenter";
import { handleFieldKeydown } from "discourse/ui-kit/select/-internals/coordinators/field-keyboard";
import type SelectAnnouncer from "discourse/ui-kit/select/-internals/coordinators/select-announcer";
import type WindowedListCoordinator from "discourse/ui-kit/select/-internals/coordinators/windowed-list-coordinator";
import type SelectEngine from "discourse/ui-kit/select/select-engine";

/** Owns focus and cursor authority for a list that stays mounted while unfocused. */
export default class DSelectListInteraction {
  @tracked filterInput: HTMLInputElement | null = null;
  @tracked focused = false;
  @tracked listboxElement: HTMLElement | null = null;

  /**
   * Whether this focus session moves real focus through the list, decided when focus enters:
   * touch screen readers ignore `aria-activedescendant`.
   */
  @tracked usesDirectFocus = false;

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
  watchCursor = modifier(() => {
    const canSeed = this.canSeed;
    const check = schedule("afterRender", () => {
      if (!canSeed && !this.#destroyed) {
        this.#clearCursor();
      }
    });
    return () => cancel(check);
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

  /** Chip presses keep focus in this select's search, as option presses do. */
  #handleRootMousedown = (event: MouseEvent): void => {
    if (
      event.target instanceof Element &&
      event.target.closest(".d-select__chip-remove")
    ) {
      this.preventPointerBlur(event);
    }
  };

  @tracked _inputFocused = false;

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

  @action
  registerFilter(element: HTMLInputElement): void {
    this.filterInput = element;
  }

  @action
  registerListbox(element: HTMLElement | null): void {
    this.listboxElement = element;
  }

  @action
  registerRoving(api: DRovingFocusApi | null): void {
    this.#roving = api;
    this.#listbox.registerListboxRoving(api);
    if (!this.canSeed) {
      this.#clearCursor();
    }
  }

  @action
  registerChipRoving(api: DRovingFocusApi | null): void {
    this.#chipRoving = api;
  }

  @action
  focusChip(index: number): boolean {
    return this.#chipRoving?.focusIndex(index) ?? false;
  }

  @action
  clearActive(): void {
    this.#clearCursor();
  }

  @action
  handleEscape(event: KeyboardEvent): void {
    if (this.#engine.filter !== "") {
      event.preventDefault();
      this.#engine.setFilter("");
    }
  }

  @action
  focusInput(): void {
    this.filterInput?.focus({ preventScroll: true });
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
