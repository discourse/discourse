import type SelectEngine from "discourse/ui-kit/select/select-engine";

/** The selection surface reached by the previous key at the start of the input. */
export type SelectionNavigationTarget = "chips" | "strip" | undefined;

/** Handles empty-query removal and logical previous-key entry into the host's selection surface. */
export function handleFieldKeydown(
  event: KeyboardEvent,
  {
    engine,
    multiple,
    locked,
    navigateToSelection,
    clearActive,
    selectionInField = true,
  }: {
    /** The engine whose held values can be removed. */
    engine: SelectEngine;
    /** Whether Backspace removes the last value instead of clearing a single value. */
    multiple: boolean | undefined;
    /** Blocks removal and selection navigation. */
    locked: boolean;
    /**
     * Whether held items show as chips in this field. Without them, a multi field's Backspace and
     * previous key leave the selection alone rather than act on items out of sight.
     */
    selectionInField?: boolean;
    /** Clears virtual list focus when an editing key moves the caret. */
    clearActive?: () => void;
    /** Consumes the event on successful entry, including any preventDefault before focus. */
    navigateToSelection: (event: KeyboardEvent) => boolean;
  }
): void {
  const input = event.target as HTMLInputElement;

  if (
    !event.isComposing &&
    ["Home", "End", "ArrowLeft", "ArrowRight"].includes(event.key)
  ) {
    clearActive?.();
    if (
      !event.shiftKey &&
      !event.ctrlKey &&
      !event.metaKey &&
      !event.altKey &&
      (event.key === "Home" || event.key === "End")
    ) {
      const caret = event.key === "Home" ? 0 : input.value.length;
      input.setSelectionRange(caret, caret);
    }
  }
  // Clearability governs the visible clear control, not empty-query keyboard removal.
  if (!event.isComposing && input.value === "" && engine.hasValue && !locked) {
    if (multiple && selectionInField && event.key === "Backspace") {
      event.preventDefault();
      // A locked last value stays; focusing its chip lets its name say why.
      if (engine.isLockedValue((engine.value as readonly unknown[]).at(-1))) {
        navigateToSelection(event);
      } else {
        engine.deselectLast();
      }
      return;
    }
    if (
      !multiple &&
      engine.hasRemovableValue &&
      (event.key === "Backspace" || event.key === "Delete")
    ) {
      event.preventDefault();
      engine.clear();
      return;
    }
  }

  if (
    (event.key === "ArrowLeft" || event.key === "ArrowRight") &&
    !event.isComposing &&
    // With a modifier the key belongs to the browser or the system, like Alt+Left for Back.
    !event.altKey &&
    !event.ctrlKey &&
    !event.metaKey &&
    !event.shiftKey &&
    input.selectionStart === 0 &&
    input.selectionEnd === 0 &&
    engine.hasValue &&
    !locked &&
    (!multiple || selectionInField) &&
    event.key ===
      (getComputedStyle(input).direction === "rtl" ? "ArrowRight" : "ArrowLeft")
  ) {
    navigateToSelection(event);
  }
}
