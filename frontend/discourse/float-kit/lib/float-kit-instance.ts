import { DEBUG } from "@glimmer/env";
import { tracked } from "@glimmer/tracking";
import { isDestroying } from "@ember/destroyable";
import { action } from "@ember/object";
import { getOwner } from "@ember/owner";
import { cancel } from "@ember/runloop";
import { service } from "@ember/service";
import type {
  FloatCloseOptions,
  FloatKitTrigger,
  TooltipOptions,
} from "discourse/float-kit/lib/constants";
import { bind } from "discourse/lib/decorators";
import { makeArray } from "discourse/lib/helpers";
import discourseLater from "discourse/lib/later";
import type Site from "discourse/models/site";

const TOUCH_OPTIONS = { passive: true, capture: true } as const;

function cancelEvent(event: Event) {
  event.preventDefault();
  event.stopImmediatePropagation();
}

/**
 * The behavior shared by every anchored float (menus and tooltips): the trigger's
 * event listeners, the touch/hover trigger handling, and the `show`/`close`
 * lifecycle hooks. Subclasses supply the concrete state and actions this base
 * orchestrates (`options`, `trigger`, `expanded`, and the trigger/pointer actions).
 */
export default abstract class FloatKitInstance {
  /**
   * The single source of truth for the float-kit modal decision: does a float with this
   * `modalForMobile` option render as a mobile modal (an `aria-modal` dialog) instead of an
   * inline popover? Exposed as a static so the instance-less caller
   * (`menu.shouldRenderInModal`, which decides before an instance exists) resolves through the
   * exact same formula and can't drift from what a float actually renders.
   */
  static resolveRenderInModal(site: Site, modalForMobile?: boolean): boolean {
    return site.mobileView && !!modalForMobile;
  }

  @service declare site: Site;

  @tracked id: string | null = null;

  /** The merged options bag; a menu or tooltip subclass narrows the exact shape. */
  abstract options: TooltipOptions;

  /**
   * The reference the float is anchored to — a real element, or a virtual one when the
   * float is positioned programmatically. Use `triggerElement` for element-only work.
   */
  abstract trigger: FloatKitTrigger;

  /** Whether the float is currently open. */
  abstract expanded: boolean;

  /** Whether a close is running while the float is still rendered. Only a menu sets it. */
  declare closing?: boolean;

  /** The rendered float body, assigned by the `apply-floating-ui` modifier. */
  declare content: HTMLElement;

  declare touchTimeout: ReturnType<typeof discourseLater>;

  declare delayedHoverTimeout: ReturnType<typeof discourseLater>;

  declare openedByDelayedHover: boolean;

  /** The pending grace-period close, if one is scheduled. */
  #hoverCloseTimer: ReturnType<typeof discourseLater> | null = null;

  /** Whether focus inside the content is currently suppressing the grace-period close. */
  #hoverFocusLocked = false;

  /** Whether THIS instance renders in a mobile modal (see {@link resolveRenderInModal}). */
  get renderInModal(): boolean {
    return FloatKitInstance.resolveRenderInModal(
      this.site,
      this.options.modalForMobile
    );
  }

  /**
   * The trigger narrowed to a real element, or `null` when it is a virtual reference.
   * The listener, focus, and containment logic all go through this so a virtual trigger
   * is a no-op rather than a runtime error.
   */
  get triggerElement(): HTMLElement | null {
    return this.trigger instanceof HTMLElement ? this.trigger : null;
  }

  /** The element the rendered float body is portalled into. */
  abstract get portalOutletElement(): HTMLElement | null;

  /**
   * How long, in milliseconds, the float stays open after the pointer leaves it.
   *
   * @returns The configured grace period, or `0` when the feature is off.
   */
  get hoverGracePeriod(): number {
    return this.options?.hoverGracePeriod ?? 0;
  }

  /**
   * Whether a grace period is configured. When it is, the trigger keeps its
   * `pointerleave` listener even on an interactive float, because the delayed close
   * replaces the immediate one rather than being skipped.
   *
   * @returns `true` when the grace period is greater than zero.
   */
  get hasHoverGracePeriod(): boolean {
    return this.hoverGracePeriod > 0;
  }

  get triggers(): string[] {
    const triggers = this.options.triggers;

    if (typeof triggers === "object" && !Array.isArray(triggers)) {
      return this.site.mobileView
        ? (triggers.mobile ?? ["click"])
        : (triggers.desktop ?? ["click"]);
    }

    return triggers ?? ["click"];
  }

  get untriggers(): string[] {
    const untriggers = this.options.untriggers;

    if (typeof untriggers === "object" && !Array.isArray(untriggers)) {
      return this.site.mobileView
        ? (untriggers.mobile ?? ["click"])
        : (untriggers.desktop ?? ["click"]);
    }

    return untriggers ?? ["click"];
  }

  get shouldTrapPointerDown() {
    return true;
  }

  abstract onClick(event: MouseEvent): Promise<void>;

  abstract onPointerMove(event: PointerEvent): Promise<void>;

  abstract onPointerLeave(event: PointerEvent): Promise<void>;

  abstract onTrigger(event?: Event): Promise<void>;

  @action
  async show() {
    await this.options.onShow?.();
  }

  @action
  // `options` is part of the shared close contract: the base relays its data, while a menu
  // additionally uses it to decide whether to refocus its trigger.
  async close(options?: FloatCloseOptions) {
    this.resetHoverCloseState();
    await this.options.onClose?.(options?.data);
  }

  /** Drops any pending grace-period close, so the float stays open. */
  @action
  cancelHoverClose() {
    cancel(this.#hoverCloseTimer ?? undefined);
    this.#hoverCloseTimer = null;
  }

  /**
   * Clears both the pending close and the focus lock. Called whenever the float
   * closes, so a lock taken while focus was inside the content cannot outlive it and
   * suppress a later close.
   */
  resetHoverCloseState() {
    this.cancelHoverClose();
    this.#hoverFocusLocked = false;
  }

  /**
   * Starts the grace period after which the float closes. Re-entering the trigger or
   * the content cancels it, which is what lets the pointer cross the gap between them
   * without the float closing underneath it.
   *
   * Does nothing when no grace period is configured, or while focus is held inside the
   * content: a keyboard user is not "hovering away" and must not be closed out.
   */
  @action
  scheduleHoverClose() {
    if (!this.hasHoverGracePeriod || this.#hoverFocusLocked) {
      return;
    }

    this.cancelHoverClose();
    this.#hoverCloseTimer = discourseLater(() => {
      this.#hoverCloseTimer = null;
      if (!this.#hoverFocusLocked) {
        this.close();
      }
    }, this.hoverGracePeriod);
  }

  /** Cancels a pending close when the pointer returns to the trigger. */
  @action
  onPointerEnterTrigger() {
    this.cancelHoverClose();
  }

  /** Holds the float open while focus is inside its content, regardless of the pointer. */
  @action
  lockHoverCloseForFocus() {
    this.#hoverFocusLocked = true;
    this.cancelHoverClose();
  }

  /** Releases the focus lock, letting the pointer govern closing again. */
  @action
  unlockHoverCloseForFocus() {
    this.#hoverFocusLocked = false;
  }

  @action
  async onFocus(event: FocusEvent) {
    await this.onTrigger(event);
  }

  @action
  async onBlur(event: FocusEvent) {
    await this.onTrigger(event);
  }

  @action
  async onFocusIn(event: FocusEvent) {
    await this.onTrigger(event);
  }

  @action
  async onFocusOut(event: FocusEvent) {
    await this.onTrigger(event);
  }

  @action
  trapPointerDown(event: PointerEvent) {
    // this is done to avoid trigger on click outside when you click on your own trigger
    // given trigger and content are not in the same div, we can't just check if target is
    // inside the menu
    if (this.shouldTrapPointerDown) {
      event.stopPropagation();
    }
  }

  @action
  onTouchStart(event: TouchEvent) {
    if (event.touches.length > 1) {
      this.onTouchCancel();
      return;
    }

    event.stopPropagation();

    const element = this.triggerElement;
    if (!element) {
      return;
    }

    element.addEventListener("touchmove", this.onTouchCancel, TOUCH_OPTIONS);
    element.addEventListener("touchcancel", this.onTouchCancel, TOUCH_OPTIONS);
    element.addEventListener("touchend", this.onTouchCancel, TOUCH_OPTIONS);
    this.touchTimeout = discourseLater(() => {
      if (isDestroying(getOwner(this)!)) {
        return;
      }

      element.addEventListener("touchend", cancelEvent, {
        once: true,
        capture: true,
      });

      this.onTrigger(event);
    }, 500);
  }

  @action
  onDelayedHoverEnter(event: PointerEvent) {
    cancel(this.delayedHoverTimeout);
    this.cancelHoverClose();
    this.delayedHoverTimeout = discourseLater(() => {
      if (this.expanded) {
        return;
      }
      this.openedByDelayedHover = true;
      this.onTrigger(event);
    }, 250);
  }

  @action
  onDelayedHoverLeave() {
    cancel(this.delayedHoverTimeout);
    if (this.expanded && this.hasHoverGracePeriod) {
      this.scheduleHoverClose();
    }
  }

  @bind
  onTouchCancel() {
    cancel(this.touchTimeout);

    const element = this.triggerElement;
    if (!element) {
      return;
    }

    element.removeEventListener("touchmove", this.onTouchCancel);
    element.removeEventListener("touchend", this.onTouchCancel);
    element.removeEventListener("touchcancel", this.onTouchCancel);
  }

  tearDownListeners() {
    this.resetHoverCloseState();

    const element = this.triggerElement;
    if (element) {
      element.removeEventListener("pointerdown", this.trapPointerDown);
    }

    if (!this.options?.listeners || !element) {
      return;
    }

    if (DEBUG) {
      this.#warnUnknownUntriggers();
    }

    makeArray(this.triggers)
      .filter(Boolean)
      .forEach((trigger) => {
        switch (trigger) {
          case "hold":
            element.removeEventListener("touchstart", this.onTouchStart);
            break;
          case "focus":
            element.removeEventListener("focus", this.onFocus);
            element.removeEventListener("blur", this.onBlur);
            break;
          case "focusin":
            element.removeEventListener("focusin", this.onFocusIn);
            element.removeEventListener("focusout", this.onFocusOut);
            break;
          case "hover":
            element.removeEventListener("pointermove", this.onPointerMove);
            if (this.hasHoverGracePeriod || !this.options.interactive) {
              element.removeEventListener("pointerleave", this.onPointerLeave);
            }
            if (this.hasHoverGracePeriod) {
              element.removeEventListener(
                "pointerenter",
                this.onPointerEnterTrigger
              );
            }

            break;
          case "delayed-hover":
            cancel(this.delayedHoverTimeout);
            element.removeEventListener(
              "pointerenter",
              this.onDelayedHoverEnter
            );
            element.removeEventListener(
              "pointerleave",
              this.onDelayedHoverLeave
            );
            break;
          case "click":
            element.removeEventListener("click", this.onClick);
            break;
          default:
            if (DEBUG) {
              // eslint-disable-next-line no-console
              console.warn(`FloatKit: unknown trigger "${trigger}".`);
            }
        }
      });

    cancel(this.touchTimeout);
  }

  setupListeners() {
    const element = this.triggerElement;
    if (element) {
      element.addEventListener("pointerdown", this.trapPointerDown);
    }

    if (!this.options?.listeners || !element) {
      return;
    }

    if (DEBUG) {
      this.#warnUnknownUntriggers();
    }

    makeArray(this.triggers)
      .filter(Boolean)
      .forEach((trigger) => {
        switch (trigger) {
          case "hold":
            element.addEventListener(
              "touchstart",
              this.onTouchStart,
              TOUCH_OPTIONS
            );
            break;
          case "focus":
            element.addEventListener("focus", this.onFocus, {
              passive: true,
            });
            element.addEventListener("blur", this.onBlur, {
              passive: true,
            });
            break;
          case "focusin":
            element.addEventListener("focusin", this.onFocusIn, {
              passive: true,
            });
            element.addEventListener("focusout", this.onFocusOut, {
              passive: true,
            });
            break;
          case "hover":
            element.addEventListener("pointermove", this.onPointerMove, {
              passive: true,
            });
            if (this.hasHoverGracePeriod || !this.options.interactive) {
              element.addEventListener("pointerleave", this.onPointerLeave, {
                passive: true,
              });
            }
            if (this.hasHoverGracePeriod) {
              element.addEventListener(
                "pointerenter",
                this.onPointerEnterTrigger,
                { passive: true }
              );
            }

            break;
          case "delayed-hover":
            element.addEventListener("pointerenter", this.onDelayedHoverEnter, {
              passive: true,
            });
            element.addEventListener("pointerleave", this.onDelayedHoverLeave, {
              passive: true,
            });
            break;
          case "click":
            element.addEventListener("click", this.onClick, {
              passive: true,
            });
            break;
          default:
            if (DEBUG) {
              // eslint-disable-next-line no-console
              console.warn(`FloatKit: unknown trigger "${trigger}".`);
            }
        }
      });
  }

  /** Untriggers need validation even though only triggers install listeners. */
  #warnUnknownUntriggers() {
    const supported = [
      "hold",
      "focus",
      "focusin",
      "hover",
      "delayed-hover",
      "click",
    ];
    for (const untrigger of makeArray(this.untriggers).filter(Boolean)) {
      if (!supported.includes(untrigger)) {
        // eslint-disable-next-line no-console
        console.warn(`FloatKit: unknown untrigger "${untrigger}".`);
      }
    }
  }
}
