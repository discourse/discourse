import { tracked } from "@glimmer/tracking";
import { registerDestructor } from "@ember/destroyable";
import { action } from "@ember/object";
import { cancel, schedule } from "@ember/runloop";
import { modifier } from "ember-modifier";
import { isTouchScreenReader } from "discourse/ui-kit/-internals/interaction-modality";
import type { DRovingFocusApi } from "discourse/ui-kit/modifiers/d-roving-focus";
import { handleFieldKeydown } from "discourse/ui-kit/select/-internals/coordinators/field-keyboard";
import type SelectAnnouncer from "discourse/ui-kit/select/-internals/coordinators/select-announcer";
import type SelectListPresenter from "discourse/ui-kit/select/-internals/coordinators/select-list-presenter";
import type WindowedListCoordinator from "discourse/ui-kit/select/-internals/coordinators/windowed-list-coordinator";
import type SelectEngine from "discourse/ui-kit/select/select-engine";

/** Owns focus and cursor authority for a list that stays mounted while unfocused. */
export default class SelectListInteraction {
  @tracked filterInput: HTMLInputElement | null = null;
  @tracked focused = false;
  @tracked inputFocused = false;
  @tracked listboxElement: HTMLElement | null = null;
  @tracked root: HTMLElement | null = null;

  /**
   * Whether this focus session moves real focus through the list, decided when focus enters:
   * touch screen readers ignore `aria-activedescendant`.
   */
  @tracked usesDirectFocus = false;

  session = 0;

  /** Registers the persistent root and its delegated focus and chip-press handlers. */
  registerRoot = modifier((element: HTMLElement) => {
    const registration = schedule("afterRender", () => {
      if (!this.#destroyed) {
        this.root = element;
      }
    });
    element.addEventListener("focusin", this.#handleFocusIn);
    element.addEventListener("focusout", this.#handleFocusOut);
    element.addEventListener("mousedown", this.#handleRootMousedown);
    return () => {
      cancel(registration);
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
  #presenter: SelectListPresenter;
  #platform: { isIOS: boolean; isAndroid: boolean };
  #roving: DRovingFocusApi | null = null;
  #stripRoving: DRovingFocusApi | null = null;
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
        this.usesDirectFocus = isTouchScreenReader(this.#platform);
      }
      this.focused = true;
      // The list is always drawn, so its typing hint mounted before anyone could hear it.
      const hint = this.root?.querySelector<HTMLElement>(
        ".d-select__type-hint"
      );
      if (entering && hint) {
        this.#announcer.announceTypeHint(hint);
      }
      this.inputFocused = inputFocused;
      if (!this.inputFocused) {
        this.#clearCursor();
      }
    });
  };

  /** Removed chips can report null relatedTarget before their replacement takes focus. */
  #handleFocusOut = (): void => {
    cancel(this.#focusCheck);
    this.#focusCheck = schedule("afterRender", () => {
      if (this.#destroyed || this.root?.contains(document.activeElement)) {
        return;
      }
      this.focused = false;
      this.inputFocused = false;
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

  constructor(options: {
    /** The shared announcement owner. */
    announcer: SelectAnnouncer;
    /** The headless selection engine. */
    engine: SelectEngine;
    /** The mounted results coordinator. */
    listbox: WindowedListCoordinator;
    /** Live presentation and lock state. */
    presenter: SelectListPresenter;
    /** The device's platform flags. */
    platform: { isIOS: boolean; isAndroid: boolean };
  }) {
    this.#announcer = options.announcer;
    this.#engine = options.engine;
    this.#listbox = options.listbox;
    this.#presenter = options.presenter;
    this.#platform = options.platform;
    registerDestructor(this, () => {
      this.#destroyed = true;
      cancel(this.#focusCheck);
      this.#announcer.cancelPending();
    });
  }

  get canSeed(): boolean {
    return (
      this.inputFocused &&
      (this.#engine.filter.length > 0 ||
        this.#presenter.shouldActivateSelected) &&
      !this.#engine.atMaximum &&
      !this.#presenter.isLocked
    );
  }

  /** Rechecks DOM ownership when a deferred announcement fires. */
  canReport(): boolean {
    return this.focused && !!this.root?.contains(document.activeElement);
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
  registerStripRoving(api: DRovingFocusApi | null): void {
    this.#stripRoving = api;
  }

  @action
  registerChipRoving(api: DRovingFocusApi | null): void {
    this.#stripRoving = api;
  }

  @action
  focusChip(index: number): boolean {
    return this.#stripRoving?.focusIndex(index) ?? false;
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
  focusStrip(index: number): boolean {
    return this.#stripRoving?.focusIndex(index) ?? false;
  }

  @action
  focusInput(): void {
    this.filterInput?.focus({ preventScroll: true });
  }

  /** Takes ownership before a press; preventing default alone cannot move sibling focus. */
  @action
  preventPointerBlur(event: MouseEvent): void {
    if (event.button !== 0 || this.#presenter.isDisabled) {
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
      locked: this.#presenter.isLocked,
      clearActive: () => this.#clearCursor(),
      navigateToSelection: (keyEvent) => {
        if (this.#stripRoving?.focusLast()) {
          keyEvent.preventDefault();
          return true;
        }
        return false;
      },
    });
    if (
      event.key === "Enter" &&
      !input.hasAttribute("aria-activedescendant") &&
      !this.#engine.belowMinChars &&
      (this.#engine.serverPending || this.#engine.serverAwaitingFirstPage) &&
      !this.#engine.serverRevealPending
    ) {
      event.preventDefault();
      event.stopImmediatePropagation();
      this.#announcer.announceStillLoading();
    } else if (
      event.key === "Enter" &&
      input.hasAttribute("aria-activedescendant")
    ) {
      // The active row owns Enter, even one it cannot pick, so it never submits a form.
      event.preventDefault();
    }
  }

  #clearCursor(): void {
    this.#roving?.clear();
    this.#listbox.clearCursor();
    this.filterInput?.removeAttribute("aria-activedescendant");
  }
}
