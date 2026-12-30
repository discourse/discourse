import Component from "@glimmer/component";
import { cached, tracked } from "@glimmer/tracking";
import { assert } from "@ember/debug";
import { action } from "@ember/object";
import didInsert from "@ember/render-modifiers/modifiers/did-insert";
import willDestroy from "@ember/render-modifiers/modifiers/will-destroy";
import { service } from "@ember/service";
import { type TrustedHTML, trustHTML } from "@ember/template";
import { waitForPromise } from "@ember/test-waiters";
import { modifier as modifierFn } from "ember-modifier";
import htmlClass from "discourse/helpers/html-class";
import EscapeLayer from "discourse/lib/-internals/escape-layer";
import { waitForAnimationEnd } from "discourse/lib/animation-utils";
import { lock, unlock } from "discourse/lib/body-scroll-lock";
import { isTesting } from "discourse/lib/environment";
import {
  dampenedOverdrag,
  getMaxAnimationTimeMs,
  shouldDeferSwipeToContent,
} from "discourse/lib/swipe-events";
import type Site from "discourse/models/site";
import type A11yService from "discourse/services/a11y";
import type AppEventsService from "discourse/services/app-events";
import type { CapabilitiesService } from "discourse/services/capabilities";
import type ModalService from "discourse/services/modal";
import DButton from "discourse/ui-kit/d-button";
import DConditionalInElement from "discourse/ui-kit/d-conditional-in-element";
import DFlashMessage, {
  type FlashAnnounce,
  type FlashType,
} from "discourse/ui-kit/d-flash-message";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import dElement from "discourse/ui-kit/helpers/d-element";
import dSwipe, { type SwipeState } from "discourse/ui-kit/modifiers/d-swipe";
import dTrapTab from "discourse/ui-kit/modifiers/d-trap-tab";

export const CLOSE_INITIATED_BY_BUTTON = "initiatedByCloseButton";
export const CLOSE_INITIATED_BY_ESC = "initiatedByESC";
export const CLOSE_INITIATED_BY_CLICK_OUTSIDE = "initiatedByClickOut";
export const CLOSE_INITIATED_BY_MODAL_SHOW = "initiatedByModalShow";
export const CLOSE_INITIATED_BY_SWIPE_DOWN = "initiatedBySwipeDown";

/**
 * Controls that do something with Enter of their own: activate, insert a
 * newline, follow a link, open a disclosure or a file picker, or pick a focused
 * listbox option.
 *
 * Membership is by evidence, not by looking interactive. A plain text input and
 * a `select` both do nothing with Enter outside a form, and a form is matched
 * separately, so exempting either would take the key away from the modal and
 * give it to nothing. Anything whose Enter behaviour has not been confirmed
 * stays out until it has been.
 */
const ENTER_HANDLING_CONTROLS = [
  "button",
  "a[href]",
  "summary",
  "textarea",
  'input[type="button"]',
  'input[type="file"]',
  'input[type="image"]',
  'input[type="reset"]',
  'input[type="submit"]',
  '[role="button"]',
  '[role="option"]',
  '[contenteditable]:not([contenteditable="false"])',
].join(", ");

/**
 * A primary action that cannot be acted on, so there is nothing for Enter to do.
 *
 * All three are needed and each misses what the others catch: the attribute is
 * the only one that sees a button rendered as a link, since `:disabled` applies
 * to form controls alone; `:disabled` is the only one that sees a control
 * disabled by an ancestor `fieldset`, which carries no attribute of its own; and
 * `aria-disabled` is the only one that sees a control kept focusable on purpose.
 */
const UNAVAILABLE_PRIMARY = '[disabled], :disabled, [aria-disabled="true"]';

const SWIPE_VELOCITY_THRESHOLD = 0.4;
const SWIPE_CLOSE_DISTANCE_RATIO = 0.25;
const SWIPE_SETTLE_EASING = "cubic-bezier(0.32, 0.72, 0, 1)";

// The consumer's close handler. DModal invokes it with an `initiatedBy` reason, but the
// closers consumers pass (the modal service's `close`, or a float that renders DModal as its
// mobile fallback) accept their own argument shapes, so this is a deliberately broad relay type.
// eslint-disable-next-line @typescript-eslint/no-explicit-any
type CloseModalCallback = (...args: any[]) => void;

interface DModalSignature {
  /** The wrapper element: a `div` or `form`, per `@tagName`. */
  Element: HTMLDivElement | HTMLFormElement;
  Args: {
    /**
     * Called to close the modal, receiving the reason it was initiated by.
     * Providing it makes the modal dismissable by default.
     */
    closeModal?: CloseModalCallback;

    /**
     * Called before the modal closes, receiving the initiating reason.
     * Returning `false` cancels the close.
     */
    beforeClose?: (args: {
      initiatedBy: string;
    }) => boolean | void | Promise<boolean | void>;

    /**
     * Whether the modal can be dismissed via the close button, Escape, a
     * backdrop click, or a swipe down. Defaults to `true` when `@closeModal`
     * is set.
     */
    dismissable?: boolean;

    /** Focus the first eligible control (default), the close button, or skip initial focus. */
    autofocus?: boolean | "close";

    /** Whether pressing Enter triggers the footer's primary action. Defaults to `true`. */
    submitOnEnter?: boolean;

    /** Whether the modal is hidden; while hidden it ignores keyboard events. */
    hidden?: boolean;

    /** Whether to render in place rather than in the modal container. */
    inline?: boolean;

    /** The wrapper element tag. Defaults to `"div"`. */
    tagName?: "div" | "form";

    /** The modal title. */
    title?: string;

    /** The subtitle shown under the title. */
    subtitle?: string;

    /** Whether to hide the header. */
    hideHeader?: boolean;

    /** Whether to hide the footer. */
    hideFooter?: boolean;

    /** Extra class applied to the header. */
    headerClass?: string;

    /** Extra class applied to the body. */
    bodyClass?: string;

    /** A flash message shown above the body. Accepts a plain string or trusted HTML. */
    flash?: string | TrustedHTML;

    /**
     * Whether and how a screen reader announces `@flash`. Defaults to `true`,
     * announcing errors and untyped messages assertively and other types
     * politely.
     */
    flashAnnounce?: FlashAnnounce;

    /**
     * Changing this value re-announces `@flash` even when its text has not
     * changed.
     */
    flashAnnounceKey?: unknown;

    /** The severity of the `@flash` message. */
    flashType?: FlashType;
  };
  Blocks: {
    /** The modal body, used when no `body` block is provided. */
    default: [];

    /** Rendered at the top of the modal, above the header. */
    aboveHeader: [];

    /** Rendered inside the header, above the title. */
    headerAboveTitle: [];

    /** Rendered as the header's primary action, on mobile. */
    headerPrimaryAction: [];

    /** Rendered below the title. */
    belowModalTitle: [];

    /** Rendered inside the header, below the title. */
    headerBelowTitle: [];

    /** Rendered below the header, before the flash and body. */
    belowHeader: [];

    /** The modal body. Takes precedence over the default block. */
    body: [];

    /** Rendered above the footer. */
    aboveFooter: [];

    /** The footer content. */
    footer: [];

    /** Rendered below the footer. */
    belowFooter: [];
  };
}

export default class DModal extends Component<DModalSignature> {
  @service declare a11y: A11yService;
  @service declare appEvents: AppEventsService;
  @service declare capabilities: CapabilitiesService;
  @service declare modal: ModalService;
  @service declare site: Site;

  @tracked animating = false;

  /** How many modals are open below this one, which stacks it above them. */
  @tracked stackDepth = 0;
  registerLiveRegionOutlet = modifierFn((el: HTMLElement) => {
    this.a11y.registerLiveRegionOutlet(el);
    return () => this.a11y.unregisterLiveRegionOutlet(el);
  });
  registerModalContainer = modifierFn((el: HTMLElement) => {
    this.#modalContainerElement = el;
  });
  setupModalBody = modifierFn((el: HTMLElement) => {
    if (this.site.desktopView) {
      return;
    }

    // `body-scroll-lock` is a vendored bundle whose optional `options` argument is typed as
    // required; passing `undefined` keeps the original single-argument call.
    lock(el, undefined);

    if (this.capabilities.isIOS) {
      this.#lockedScrollY = window.scrollY;
      this.appEvents.on(
        "keyboard-visibility-change",
        this,
        this.resetDocumentScrollOnIOS
      );
    }

    return () => {
      unlock(el, undefined);

      if (this.capabilities.isIOS) {
        this.appEvents.off(
          "keyboard-visibility-change",
          this,
          this.resetDocumentScrollOnIOS
        );
      }
    };
  });
  #escapeLayer = new EscapeLayer(this, () => !this.args.hidden, {
    modal: true,
  });
  #modalContainerElement?: HTMLElement;
  #lockedScrollY?: number;
  @tracked _wrapperElement?: HTMLElement;

  /** Registered on insert; every reader runs after the modal has rendered. */
  get #modalContainer(): HTMLElement {
    const element = this.#modalContainerElement;
    assert("DModal: the container is read before it was registered", element);
    return element;
  }

  get autofocus() {
    return this.args.autofocus !== false;
  }

  get autofocusClose() {
    return this.args.autofocus === "close";
  }

  get dismissable() {
    if (!this.args.closeModal) {
      return false;
    } else if ("dismissable" in this.args) {
      return this.args.dismissable;
    } else {
      return true;
    }
  }

  // Could be optimised to remove classic component once RFC389 is implemented
  // https://rfcs.emberjs.com/id/0389-dynamic-tag-names
  @cached
  get dynamicElement() {
    const tagName = this.args.tagName || "div";
    if (!["div", "form"].includes(tagName)) {
      throw `@tagName must be form or div`;
    }

    return dElement(tagName);
  }

  get flashAnnounce(): FlashAnnounce {
    return this.args.flashAnnounce ?? true;
  }

  get mobileDismissable() {
    return this.site.mobileView && this.dismissable;
  }

  get stackStyle() {
    if (this.stackDepth) {
      return trustHTML(`--d-modal-depth: ${this.stackDepth}`);
    }
  }

  @action
  resetDocumentScrollOnIOS(visible: boolean) {
    // iOS scrolls the page to the focused input when the keyboard opens
    // as a result when an input is within a dropdown within a modal, the modal is scrolled out of view.
    // This forces the modal back to the correct visible position.
    if (!visible) {
      return;
    }

    window.scrollTo(0, this.#lockedScrollY ?? 0);
  }

  @action
  async setupModal(el: HTMLElement) {
    document.documentElement.addEventListener(
      "keydown",
      this.handleDocumentKeydown,
      { capture: true }
    );

    this._wrapperElement = el;

    if (!this.args.inline) {
      // Modals render into one shared container, so the ones before this are open below it.
      let sibling = el.previousElementSibling;
      while (sibling) {
        if (sibling.classList.contains("d-modal")) {
          this.stackDepth++;
        }
        sibling = sibling.previousElementSibling;
      }
    }

    this.animating = true;

    this.#modalContainer.classList.add("is-entering");
    await this.#animationEnd(this.#modalContainer);
    this.#modalContainer.classList.remove("is-entering");

    this.animating = false;
  }

  @action
  cleanupModal() {
    document.documentElement.removeEventListener(
      "keydown",
      this.handleDocumentKeydown,
      { capture: true }
    );
  }

  @action
  handleSwipeStart(swipeState: SwipeState, event: Event) {
    if (shouldDeferSwipeToContent(swipeState, this.#modalContainer)) {
      event.preventDefault();
    }
  }

  @action
  async handleSwipe(swipeEvent: SwipeState) {
    if (this.animating) {
      return;
    }

    // applied instantly so the modal tracks the finger 1:1; easing only
    // happens when the gesture ends
    const position =
      swipeEvent.deltaY >= 0
        ? swipeEvent.deltaY
        : -dampenedOverdrag(-swipeEvent.deltaY);

    await this.#animateWrapperPosition(position, 0);
  }

  @action
  async handleSwipeEnded(swipeEvent: SwipeState) {
    if (this.animating) {
      // if the modal is animating we don't want to risk resetting the position
      // as the user releases the swipe at the same time
      return;
    }

    const closeDistance =
      this.#modalContainer.clientHeight * SWIPE_CLOSE_DISTANCE_RATIO;

    if (
      swipeEvent.goingUp() ||
      swipeEvent.deltaY <= 0 ||
      (swipeEvent.velocityY < SWIPE_VELOCITY_THRESHOLD &&
        swipeEvent.deltaY < closeDistance)
    ) {
      return await this.#animateWrapperPosition(0, getMaxAnimationTimeMs());
    }

    this.closeModal(CLOSE_INITIATED_BY_SWIPE_DOWN);
  }

  @action
  handleWrapperPointerDown(e: PointerEvent) {
    // prevents hamburger menu to close on modal backdrop click
    e.stopPropagation();
  }

  @action
  handleWrapperClick(e: MouseEvent) {
    if (e.button !== 0) {
      return; // Non-default mouse button
    }

    if (!this.dismissable) {
      return;
    }

    return this.closeModal(CLOSE_INITIATED_BY_CLICK_OUTSIDE);
  }

  @action
  async closeModal(initiatedBy: string) {
    if (!this.args.closeModal) {
      return;
    }

    if (this.args.beforeClose) {
      const canClose = await this.args.beforeClose({ initiatedBy });
      if (canClose === false) {
        return;
      }
    }

    try {
      this.animating = true;

      if (this.site.desktopView) {
        await this.#animatePopOff();
      } else if (initiatedBy === CLOSE_INITIATED_BY_SWIPE_DOWN) {
        await this.#animateSwipeDismiss();
      } else {
        const backdrop = this._wrapperElement?.nextElementSibling;
        this.#modalContainer.classList.add("is-exiting");
        if (backdrop) {
          backdrop.classList.add("is-exiting");
        }

        await this.#animationEnd(this.#modalContainer);
      }
    } finally {
      this.animating = false;
      this.args.closeModal({ initiatedBy });
    }
  }

  @action
  handleDocumentKeydown(event: KeyboardEvent) {
    if (this.args.hidden) {
      return;
    }

    if (event.isComposing || event.keyCode === 229) {
      return;
    }

    // A dialog opens above every modal and handles its own keys.
    if (document.activeElement?.closest(".dialog-container")) {
      return;
    }

    if (event.key === "Escape" && !this.#escapeLayer.isTop(event)) {
      return;
    }

    // Prevent keyboard events from leaking to elements behind the modal.
    // Allow events when focus is inside another modal stacked above this one,
    // or inside a menu, tooltip, or calendar popup opened from this modal,
    // since those render outside the modal DOM.
    if (
      !this._wrapperElement?.contains(document.activeElement) &&
      !document.activeElement?.closest(
        ".d-modal, .fk-d-menu, .fk-d-menu-modal, .fk-d-tooltip, .pika-single"
      )
    ) {
      event.stopPropagation();
      event.preventDefault();
    }

    if (
      event.key === "Escape" &&
      this.dismissable &&
      !this.#focusedSearchClaimsEscape()
    ) {
      event.stopPropagation();
      this.closeModal(CLOSE_INITIATED_BY_ESC);
    }

    // A modal opened above this one owns Enter. Popups and tooltips don't, since
    // the shortcut is the modal's own.
    if (
      event.key === "Enter" &&
      this.#escapeLayer.isTopModal(event) &&
      this.#shouldTriggerClickOnEnter(event)
    ) {
      // The first primary is the modal's primary action, and stays so whether or
      // not it can currently act. Excluding unavailable ones in the selector
      // instead would not find nothing, it would find the NEXT primary along —
      // which in a footer that pairs a disabled submit with a close button means
      // Enter closing the modal.
      const primary = this._wrapperElement?.querySelector<HTMLElement>(
        ".d-modal__footer .btn-primary"
      );
      // Swallowing the key with nothing to submit would suppress whatever the
      // browser, or the focused control, would otherwise have done with it.
      if (primary && !primary.matches(UNAVAILABLE_PRIMARY)) {
        primary.click();
        event.preventDefault();
      }
    }
  }

  @action
  handleCloseButton() {
    this.closeModal(CLOSE_INITIATED_BY_BUTTON);
  }

  #shouldTriggerClickOnEnter(event: KeyboardEvent) {
    if (this.args.submitOnEnter === false) {
      return false;
    }

    // Skip when in a form or a select-kit element, and when focus is on
    // something that acts on Enter itself: this listens on the document in the
    // capture phase, so it sees Enter before the focused control does. Without
    // the exemption, pressing Enter submits the modal out from under whatever
    // control a keyboard user is standing on, which is never what they asked
    // for.
    if (
      (event.target as HTMLElement)?.closest("form") ||
      document.activeElement?.closest("form") ||
      document.activeElement?.closest(ENTER_HANDLING_CONTROLS) ||
      document.activeElement?.closest(".select-kit") ||
      this.#focusedComboboxClaimsEnter() ||
      // A select's search field handles Enter itself, even with no list to pick from.
      !!document.activeElement?.closest(".d-select__filter")
    ) {
      return false;
    }

    return true;
  }

  /**
   * A select-only combobox opens or picks on Enter. A text-entry combobox picks
   * only while its list is open; closed, it is a text field like any other and
   * the modal keeps the key.
   */
  #focusedComboboxClaimsEnter() {
    const combobox = document.activeElement?.closest('[role="combobox"]');
    if (!combobox) {
      return false;
    }

    const isTextEntry =
      combobox instanceof HTMLInputElement ||
      combobox instanceof HTMLTextAreaElement;

    return !isTextEntry || combobox.getAttribute("aria-expanded") === "true";
  }

  /**
   * A search field in this modal that drives a listbox clears its own query on Escape, so the
   * first Escape empties the search and only the next one closes the modal. Plain search fields
   * don't hold the key: not every browser clears them on Escape. A field in a layer below does
   * not hold this modal open.
   */
  #focusedSearchClaimsEscape() {
    const field = this.#focusedListField();
    return (
      !!field && field.value !== "" && !!this._wrapperElement?.contains(field)
    );
  }

  /**
   * The focused field when it drives a rendered listbox through `aria-autocomplete` and
   * `aria-controls`, or a select's search field; otherwise `null`.
   */
  #focusedListField(): HTMLInputElement | null {
    const field = document.activeElement;
    if (
      !(field instanceof HTMLInputElement) ||
      !field.hasAttribute("aria-autocomplete")
    ) {
      return null;
    }
    // A select's search with no listbox (one that matched nothing, or is below a minimum
    // length) still owns its keys.
    if (field.classList.contains("d-select__filter")) {
      return field;
    }

    const controlsListbox = (field.getAttribute("aria-controls") ?? "")
      .split(/\s+/)
      .some(
        (id) =>
          id && document.getElementById(id)?.getAttribute("role") === "listbox"
      );
    return controlsListbox ? field : null;
  }

  #animateBackdropOpacity(position: number) {
    const backdrop = this._wrapperElement?.nextElementSibling;

    if (!backdrop) {
      return;
    }

    const opacity = 1 - position / this.#modalContainer.clientHeight;

    waitForPromise(
      backdrop.animate([{ opacity: Math.max(0, Math.min(opacity, 0.6)) }], {
        fill: "forwards",
      }).finished
    );
  }

  async #animateWrapperPosition(position: number, duration: number) {
    this.#animateBackdropOpacity(position);

    await waitForPromise(
      this.#modalContainer.animate(
        [{ transform: `translateY(${position}px)` }],
        {
          fill: "forwards",
          duration,
          easing: SWIPE_SETTLE_EASING,
        }
      ).finished
    );
  }

  // dismisses from the current dragged position; the `is-exiting` CSS
  // animation can't be used here as it animates from translateY(0) and is
  // overridden by the drag's fill-forwards animations anyway
  async #animateSwipeDismiss() {
    const duration = getMaxAnimationTimeMs();
    const backdrop = this._wrapperElement?.nextElementSibling;

    if (backdrop) {
      waitForPromise(
        backdrop.animate([{ opacity: 0 }], { fill: "forwards", duration })
          .finished
      );
    }

    await waitForPromise(
      this.#modalContainer.animate([{ transform: "translateY(100%)" }], {
        fill: "forwards",
        duration,
        easing: SWIPE_SETTLE_EASING,
      }).finished
    );
  }

  async #animatePopOff() {
    const backdrop = this._wrapperElement?.nextElementSibling;

    if (!backdrop) {
      return;
    }

    this.#modalContainer.classList.add("is-exiting");
    backdrop.classList.add("is-exiting");

    await waitForPromise(
      Promise.all([
        this.#animationEnd(this.#modalContainer),
        this.#animationEnd(backdrop),
      ])
    );
  }

  /** Tests skip the wait, as `animateClosing` does, so no modal costs a test its animation. */
  #animationEnd(element: Element): Promise<unknown> {
    return isTesting() ? Promise.resolve() : waitForAnimationEnd(element);
  }

  <template>
    {{! eslint-disable ember/template-no-invalid-interactive }}

    <DConditionalInElement
      @append={{true}}
      @element={{this.modal.containerElement}}
      @inline={{@inline}}
    >
      {{#unless @inline}}
        {{htmlClass "modal-open"}}
      {{/unless}}
      <this.dynamicElement
        {{! The title element lives in the header, so hiding the header leaves this pointing at
            nothing. A dangling reference is dropped when the accessible name is computed, which
            leaves the dialog unnamed. Such a modal should supply its own label attribute. }}
        aria-labelledby={{if
          (and @title (not @hideHeader))
          "discourse-modal-title"
        }}
        aria-modal="true"
        class={{dConcatClass
          "modal d-modal"
          (if this.animating "is-animating")
          (if this.stackDepth "--nested")
        }}
        data-keyboard="false"
        role="dialog"
        style={{this.stackStyle}}
        ...attributes
        {{didInsert this.setupModal}}
        {{willDestroy this.cleanupModal}}
        {{dTrapTab preventScroll=false autofocus=this.autofocus}}
      >
        <div
          class="d-modal__container"
          {{this.registerModalContainer}}
          {{dSwipe
            onDidStartSwipe=this.handleSwipeStart
            onDidSwipe=this.handleSwipe
            onDidEndSwipe=this.handleSwipeEnded
            enabled=this.dismissable
          }}
        >
          {{yield to="aboveHeader"}}

          {{#if
            (and
              (not @hideHeader)
              (or
                this.dismissable
                @title
                (has-block "headerBelowTitle")
                (has-block "headerAboveTitle")
              )
            )
          }}
            <div
              class={{dConcatClass
                "d-modal__header"
                (if
                  (and this.mobileDismissable (has-block "headerPrimaryAction"))
                  "--has-primary-action"
                )
                @headerClass
              }}
            >
              {{yield to="headerAboveTitle"}}

              {{#if
                (and this.mobileDismissable (has-block "headerPrimaryAction"))
              }}
                <div class="d-modal__dismiss-action">
                  <DButton
                    autofocus={{this.autofocusClose}}
                    class="btn-transparent d-modal__dismiss-action-button"
                    @action={{this.handleCloseButton}}
                    @label="cancel"
                    @title="modal.close"
                  />
                </div>
              {{/if}}

              {{#if @title}}
                <div class="d-modal__title">
                  <h1
                    class="d-modal__title-text"
                    id="discourse-modal-title"
                  >{{@title}}</h1>

                  {{#if @subtitle}}
                    <p class="d-modal__subtitle-text">{{@subtitle}}</p>
                  {{/if}}

                  {{yield to="belowModalTitle"}}
                </div>
              {{/if}}
              {{yield to="headerBelowTitle"}}

              {{#if
                (and this.site.mobileView (has-block "headerPrimaryAction"))
              }}
                <div class="d-modal__primary-action">
                  {{yield to="headerPrimaryAction"}}
                </div>
              {{else if this.dismissable}}
                <DButton
                  autofocus={{this.autofocusClose}}
                  class="btn-transparent modal-close"
                  @action={{this.handleCloseButton}}
                  @icon="xmark"
                  @title="modal.close"
                />
              {{/if}}
            </div>
          {{/if}}

          {{yield to="belowHeader"}}

          <DFlashMessage
            id="modal-alert"
            @announce={{this.flashAnnounce}}
            @announceKey={{@flashAnnounceKey}}
            @flash={{@flash}}
            @type={{@flashType}}
          />

          <div
            class={{dConcatClass "d-modal__body" @bodyClass}}
            tabindex="-1"
            {{this.setupModalBody}}
          >
            {{#if (has-block "body")}}
              {{yield to="body"}}
            {{else}}
              {{yield}}
            {{/if}}
          </div>

          {{#if (and (has-block "aboveFooter") (not @hideFooter))}}
            {{yield to="aboveFooter"}}
          {{/if}}

          {{#if (and (has-block "footer") (not @hideFooter))}}
            <div class="d-modal__footer">
              {{yield to="footer"}}
            </div>
          {{/if}}

          {{yield to="belowFooter"}}

          {{! Announcements are read from here while the dialog is open: content outside an
            open modal dialog is left out of the accessibility tree. It sits inside the
            container so that screen readers count one item in the dialog, not two. }}
          <div
            class="d-modal__live-region-outlet"
            {{this.registerLiveRegionOutlet}}
          ></div>
          <span class="d-modal__focus-end sr-only" tabindex="0"></span>
        </div>
        {{! Menus opened from the dialog render here, for the same reason. }}
        <div class="d-modal__float-outlet" data-float-outlet></div>
      </this.dynamicElement>
      {{#unless @inline}}
        {{! eslint-disable ember/template-no-pointer-down-event-binding }}
        <div
          class={{dConcatClass
            "d-modal__backdrop"
            (if this.stackDepth "--nested")
          }}
          style={{this.stackStyle}}
          {{dSwipe
            onDidSwipe=this.handleSwipe
            onDidEndSwipe=this.handleSwipeEnded
            enabled=this.dismissable
          }}
          {{on "click" this.handleWrapperClick}}
          {{on "pointerdown" this.handleWrapperPointerDown}}
        ></div>
      {{/unless}}
    </DConditionalInElement>
  </template>
}
