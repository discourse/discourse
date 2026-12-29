import { tracked } from "@glimmer/tracking";
import { untrack } from "@glimmer/validator";
import { assert } from "@ember/debug";
import { isDestroying } from "@ember/destroyable";
import { action } from "@ember/object";
import { guidFor } from "@ember/object/internals";
import Owner, { getOwner, setOwner } from "@ember/owner";
import { cancel } from "@ember/runloop";
import { service } from "@ember/service";
import {
  type FloatCloseOptions,
  type FloatKitTrigger,
  MENU,
  type MenuOptions,
} from "discourse/float-kit/lib/constants";
import { dialogFloatOutlet } from "discourse/float-kit/lib/dialog-float-outlet";
import FloatKitInstance from "discourse/float-kit/lib/float-kit-instance";
import type MenuService from "discourse/float-kit/services/menu";
import { animateClosing, waitForPaint } from "discourse/lib/animation-utils";

/**
 * The concrete float instance backing a menu. It holds the menu's options,
 * open/close state, and portal outlet, and implements the trigger and lifecycle
 * hooks that `FloatKitInstance` orchestrates. A menu refocuses its trigger when
 * it closes. Its trigger reports it collapsed as soon as a close starts, while
 * the menu stays on the page until the close removes it.
 */
export default class DMenuInstance extends FloatKitInstance {
  @service declare menu: MenuService;

  /**
   * Whether the menu is open. It stays true until a close removes the menu, through the
   * closing fade; `closing` says when a close has started.
   */
  @tracked expanded = false;

  /**
   * Whether a close of the menu's current opening is running while its trigger is on the page.
   * The trigger reports the menu collapsed from then on, while `expanded` keeps it rendered until
   * the close removes it. Reopening the menu clears it.
   */
  @tracked closing = false;

  /**
   * Whether the trigger is disabled. While true, a trigger event (click/focus/hover/hold) does
   * not open the menu — the single reactive veto for every listener the base wires once at
   * registration. `<DMenu>` keeps this in sync with its `@disabled` argument; it does not touch
   * focusability or the trigger's own ARIA, which stay the caller's concern.
   */
  @tracked disabled = false;

  /**
   * Whether the menu's trigger is managed outside the `<DMenu />` component. It
   * is set when the menu is created through the `menu` service, where the
   * trigger and content live in separate parts of the DOM and are rendered by
   * `DHeadlessMenu` rather than by `DMenu`.
   */
  @tracked detachedTrigger = false;

  /**
   * The merged menu options: the defaults from `MENU.options` with the caller's
   * overrides applied in the constructor.
   */
  @tracked options: MenuOptions;
  @tracked portalOutletOverrideElement?: HTMLElement | null;

  /** The close in progress, which a later close joins instead of running its own. */
  #pendingClose: Promise<void> | null = null;

  /** The options of the close in progress, merged with those of every close that joined it. */
  #pendingCloseOptions: FloatCloseOptions = {};

  @tracked _trigger?: FloatKitTrigger;

  constructor(owner: Owner, options: Partial<MenuOptions> = {}) {
    super();

    setOwner(this, owner);

    const merged = { ...MENU.options, ...options };

    // `trapTab` defaults to true and the two are alternatives, so inline ordering has to switch
    // it off itself or every caller would carry a second flag. An explicit `trapTab: true` is
    // left alone for `DFloatBody` to assert on rather than resolved silently here.
    if (options.inlineTabOrder && options.trapTab === undefined) {
      merged.trapTab = false;
    }

    this.options = merged;
    this.portalOutletOverrideElement = options.portalOutletElement;
  }

  /**
   * Set when the trigger registers, which comes before the float can show or
   * hand out its API. A read before then is a bug, so it asserts.
   */
  get trigger(): FloatKitTrigger {
    const trigger = this._trigger;
    assert("DMenuInstance: the trigger is read before it registered", trigger);
    return trigger;
  }

  set trigger(element: FloatKitTrigger) {
    this._trigger = element;
    this.id =
      (element instanceof HTMLElement && element.id) || guidFor(element);
    this.setupListeners();
  }

  get portalOutletElement() {
    return (
      this.portalOutletOverrideElement ||
      dialogFloatOutlet(this._trigger) ||
      document.getElementById("d-menu-portals")
    );
  }

  get shouldTrapPointerDown() {
    return this.expanded;
  }

  /**
   * Whether focus currently sits inside the menu's content. Read before the content is torn
   * down, because a menu that owns focus has to hand it back on close — otherwise closing
   * strands focus on a removed element and the browser drops it to the body.
   */
  get #ownsFocus(): boolean {
    return !!this.content?.contains(document.activeElement);
  }

  /**
   * Where focus goes once the menu has closed. `focusTarget` is resolved here rather than when
   * the menu opened, so an action that replaces or removes the element it named still returns
   * focus to whatever now stands in its place. The trigger element is the fallback, and is
   * `null` for a menu anchored to a virtual reference — which is exactly the case `focusTarget`
   * exists to serve.
   */
  get #focusReturnTarget(): HTMLElement | null {
    const { focusTarget } = this.options;

    // An absent thunk means "no opinion", so the trigger is the fallback. A thunk that returns
    // `null` is an opinion — the caller looked and decided nothing should take focus — so it is
    // honoured rather than falling through to the trigger.
    return focusTarget ? focusTarget() : this.triggerElement;
  }

  get #focusIsUnowned(): boolean {
    const { activeElement } = document;
    return !activeElement || activeElement === document.body;
  }

  /**
   * Closes the menu: the trigger reports it collapsed at once, then the menu fades, is removed,
   * hands focus back and runs `onClose`. A close started while the same opening is closing
   * joins that close, so `onClose` runs once. A trigger that isn't on the page skips the
   * collapsed state and its wait.
   *
   * @param options - Whether to refocus the trigger, and the data for `onClose`.
   * @returns Resolves when the menu is closed.
   */
  @action
  close(options: FloatCloseOptions = {}): Promise<void> {
    // A focus handler can close the menu from inside another component's tracked code, as when a
    // dialog's modifier moves focus off the trigger. Reading the menu's state there would make
    // that code run again when the close finishes, and the dialog's rerun hides the dialog.
    return untrack(() => this.#startClose(options));
  }

  @action
  async show() {
    await super.show();
    await this.menu.show(this);
  }

  @action
  async onPointerMove(event: PointerEvent) {
    if (this.expanded && this.triggerElement?.contains(event.target as Node)) {
      return;
    }

    await this.onTrigger(event);
  }

  @action
  async onClick(event: MouseEvent) {
    cancel(this.delayedHoverTimeout);

    if (this.openedByDelayedHover) {
      this.openedByDelayedHover = false;
      return;
    }

    if (this.expanded && this.untriggers.includes("click")) {
      return await this.onUntrigger(event);
    }

    await this.onTrigger(event);
  }

  @action
  async onPointerLeave(event: PointerEvent) {
    if (!this.untriggers.includes("hover")) {
      return;
    }
    if (this.hasHoverGracePeriod) {
      this.scheduleHoverClose();
      return;
    }
    await this.onUntrigger(event);
  }

  @action
  async onTrigger(event: Event) {
    // Consume the trigger event even when disabled, so a disabled trigger inside a clickable
    // ancestor doesn't fall through and activate it — an enabled trigger would have consumed it.
    event.stopPropagation();

    if (this.disabled) {
      this.openedByDelayedHover = false;
      return;
    }

    await this.options.beforeTrigger?.(this);

    if (this.disabled) {
      this.openedByDelayedHover = false;
      return;
    }

    await this.show();
  }

  @action
  async onUntrigger(event: Event) {
    event.stopPropagation();

    await this.close();
  }

  @action
  destroy() {
    this.close();
    this.tearDownListeners();
  }

  /** Starts a close, or joins the one running for the same opening. */
  #startClose(options: FloatCloseOptions): Promise<void> {
    if (this.#pendingClose && this.closing) {
      // Focus still returns if either close asked for it, and `onClose` gets the latest data.
      const pending = this.#pendingCloseOptions;
      pending.focusTrigger =
        pending.focusTrigger !== false || options.focusTrigger !== false;
      if ("data" in options) {
        pending.data = options.data;
      }
      return this.#pendingClose;
    }

    this.#pendingCloseOptions = { ...options };
    const run: Promise<void> = this.#close(this.#pendingCloseOptions).finally(
      () => {
        // A close of a later opening may have started meanwhile, and its state stays.
        if (this.#pendingClose === run) {
          this.#pendingClose = null;
          this.closing = false;
        }
      }
    );
    this.#pendingClose = run;
    return run;
  }

  /**
   * Runs one close. It reads `options` only once it has waited, so a close that joins it in the
   * meantime still counts.
   */
  async #close(options: FloatCloseOptions): Promise<void> {
    this.resetHoverCloseState();
    this.openedByDelayedHover = false;

    if (isDestroying(getOwner(this)!)) {
      return;
    }

    const ownedFocus = this.#ownsFocus;

    // Screen readers read the trigger's state when focus returns to it. A state change sent in
    // the same update as that focus can reach them after it, and the menu is announced as still
    // expanded. So the trigger reports the menu collapsed now, and the removal and the focus
    // wait until that state has been painted. The fade usually covers the wait; without it
    // (reduced motion), the wait is what keeps the two apart. A trigger that has left the page,
    // as when the menu is torn down, has no state to read, so its menu doesn't wait for a paint.
    let collapsePainted: Promise<void> | undefined;
    if (this.expanded && this.triggerElement?.isConnected) {
      this.closing = true;
      collapsePainted = waitForPaint();
    }

    await animateClosing(this.content);
    await collapsePainted;

    if (isDestroying(getOwner(this)!)) {
      return;
    }

    await this.menu.close(this);

    // A caller that closes without asking for the trigger to be refocused (a click outside,
    // say) still must not lose focus altogether. Recheck rather than trusting `ownedFocus`:
    // closing is animated, so by now the click may have deliberately focused something else,
    // and only focus left with no owner is ours to restore.
    if (
      (options.focusTrigger ?? true) ||
      (ownedFocus && this.#focusIsUnowned)
    ) {
      this.#focusReturnTarget?.focus();
    }

    await super.close(options);
  }
}
