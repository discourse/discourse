import { assert } from "@ember/debug";
import { registerDestructor } from "@ember/destroyable";
import type Owner from "@ember/owner";
import { service } from "discourse/lib/service";
import Modifier, { type ArgsFor } from "ember-modifier";
import { bind } from "discourse/lib/decorators";
import { focusOffScreen } from "discourse/modifiers/prevent-scroll-on-focus";
import type { CapabilitiesService } from "discourse/services/capabilities";
import CapabilitiesServiceInjected from "discourse/services/capabilities";

const FOCUSABLE_ELEMENTS =
  "details:not(.is-disabled) summary, [autofocus], a, input, select, textarea, summary, [role='combobox'][tabindex='0'], [role='button'][tabindex='0']";

/**
 * Whether an element can actually take focus, and so may serve as a tab stop.
 *
 * The selector above matches on tag name alone, so it collects controls the user cannot reach.
 * Treating one as a stop breaks the wrap outright: `focus()` on an unfocusable element does
 * nothing, focus stays where it was, and Tab appears dead.
 *
 * The eligibility rules match `d-roving-focus`'s, deliberately — both answer "may focus land
 * here?", and a control that one kit skips while the other stops on is a bug in whichever is
 * wrong. Only the navigation semantics differ. Ordered cheapest-first, with the computed style
 * last because resolving it is the expensive predicate.
 */
function canHoldFocus(element: HTMLElement): boolean {
  // Catches controls disabled through an ancestor fieldset too, unlike the IDL property.
  if (element.matches(":disabled")) {
    return false;
  }

  // Inertness applies to descendants, so the candidate's own attribute is insufficient.
  if (element.closest("[inert]")) {
    return false;
  }

  // `offsetParent` is null for a `display: none` subtree; the rect checks keep a
  // `position: fixed` control, which reports no `offsetParent` while still being visible.
  const occupiesLayout =
    element.offsetParent ||
    element.getClientRects().length ||
    element.getBoundingClientRect().width;

  if (!occupiesLayout) {
    return false;
  }

  // `visibility: hidden` still occupies layout but cannot be focused.
  return getComputedStyle(element).visibility === "visible";
}

interface DTrapTabSignature {
  /** The element the tab trap is attached to. */
  Element: HTMLElement;
  Args: {
    Named: {
      /** Whether focusing an element should prevent scrolling. Defaults to `true`. */
      preventScroll?: boolean;

      /** Whether to focus the first focusable element on setup. Defaults to `true`. */
      autofocus?: boolean;
    };
    Positional: [];
  };
}

export default class DTrapTabModifier extends Modifier<DTrapTabSignature> {
  @service(() => CapabilitiesServiceInjected)
  declare capabilities: CapabilitiesService;

  #element: HTMLElement | null = null;
  #endGuard: HTMLElement | null = null;
  #originalElement?: HTMLElement;
  #preventScroll = true;
  #wrappingBackwards = false;

  constructor(owner: Owner, args: ArgsFor<DTrapTabSignature>) {
    super(owner, args);
    registerDestructor(this, () => this.#cleanup());
  }

  modify(
    element: HTMLElement,
    _positional: [],
    { preventScroll, autofocus }: DTrapTabSignature["Args"]["Named"]
  ) {
    autofocus ??= true;
    this.#preventScroll = preventScroll ?? true;

    // Focusing can consume tracked state through synchronous focus handlers.
    // Later modifier updates must not repeat installation autofocus.
    if (this.#originalElement) {
      return;
    }

    this.#originalElement = element;
    this.#element =
      element.querySelector<HTMLElement>(".d-modal__container") || element;
    this.#endGuard = this.#element.querySelector<HTMLElement>(
      ":scope > .d-modal__focus-end"
    );
    this.#endGuard?.addEventListener("focus", this._wrapFromEnd);
    this.#originalElement.addEventListener("keydown", this.trapTab);

    // on first trap we don't allow to focus modal-close
    // and apply manual focus only if we don't have any autofocus element
    const autofocusedElement =
      this.#element.querySelector<HTMLElement>("[autofocus]");

    if (
      autofocus &&
      (!autofocusedElement || document.activeElement !== autofocusedElement)
    ) {
      // if there's not autofocus, or the activeElement, is not the autofocusable element
      // attempt to focus the first of the focusable elements or just the modal-body
      // to make it possible to scroll with arrow down/up
      // Same eligibility as the Tab wrap: focusing an unfocusable first control silently does
      // nothing, leaving focus outside the trap with no way in.
      const target =
        autofocusedElement ||
        Array.from(
          this.#element.querySelectorAll<HTMLElement>(
            FOCUSABLE_ELEMENTS + ", button:not(.modal-close)"
          )
        ).find(canHoldFocus) ||
        this.#element.querySelector<HTMLElement>(".d-modal__body");

      if (target) {
        target.focus({
          preventScroll: this.#preventScroll,
        });

        if (this.capabilities.isIOS) {
          focusOffScreen(target);
        }
      }
    }
  }

  @bind
  trapTab(event: KeyboardEvent) {
    if (event.key !== "Tab") {
      return;
    }

    // The listener is attached in `modify`, after the element is set.
    const trapElement = this.#element;
    assert("dTrapTab: Tab was trapped before `modify`", trapElement);

    const filteredFocusableElements = this.#tabStops(trapElement);
    const firstFocusableElement = filteredFocusableElements[0];
    const lastFocusableElement =
      filteredFocusableElements[filteredFocusableElements.length - 1];

    if (event.shiftKey) {
      if (document.activeElement === firstFocusableElement) {
        if (
          lastFocusableElement instanceof HTMLIFrameElement &&
          this.#endGuard
        ) {
          // Let the browser enter the frame at its last tab stop, even across origins.
          this.#wrappingBackwards = true;
          this.#endGuard.focus({ preventScroll: true });
          this.#wrappingBackwards = false;
          return;
        }
        lastFocusableElement?.focus();
        event.preventDefault();
      }
    } else {
      if (document.activeElement === lastFocusableElement) {
        event.preventDefault();
        (
          trapElement.querySelector<HTMLElement>(".modal-close") ||
          firstFocusableElement
        )?.focus({ preventScroll: this.#preventScroll });
      }
    }
  }

  #cleanup() {
    this.#endGuard?.removeEventListener("focus", this._wrapFromEnd);
    this.#originalElement?.removeEventListener("keydown", this.trapTab);
  }

  #tabStops(element: HTMLElement) {
    let selector = FOCUSABLE_ELEMENTS + ", button:enabled";
    if (this.#endGuard) {
      selector += ", iframe, [tabindex]";
    }
    return Array.from(element.querySelectorAll<HTMLElement>(selector)).filter(
      (candidate) =>
        candidate !== this.#endGuard &&
        candidate.tabIndex >= 0 &&
        canHoldFocus(candidate)
    );
  }

  @bind
  _wrapFromEnd() {
    // Key events inside a frame never reach the surrounding dialog.
    if (this.#element && !this.#wrappingBackwards) {
      const target =
        this.#tabStops(this.#element)[0] ??
        this.#element.querySelector<HTMLElement>(".d-modal__body");
      target?.focus({ preventScroll: this.#preventScroll });
    }
  }
}
