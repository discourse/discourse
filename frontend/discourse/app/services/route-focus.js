import Service, { service } from "@ember/service";

/**
 * Carries keyboard focus to a control that a route change renders again.
 *
 * A route change can destroy the control that started it and render a new copy of it on the
 * new page. Focus then falls to the document, and screen readers lose their place. The control
 * remembers a key before it navigates, and its new copy claims the key when it is inserted.
 */
export default class RouteFocusService extends Service {
  @service router;

  #landed = false;
  #pendingKey = null;

  /**
   * Forgets the key once a later navigation starts. A control that stays on its page is never
   * claimed, and its key must not pull focus to it on some later page.
   */
  #expire = () => {
    if (this.#landed) {
      this.#landed = false;
      this.#pendingKey = null;
    }
  };

  #markLanded = () => {
    if (this.#pendingKey) {
      this.#landed = true;
    }
  };

  init() {
    super.init(...arguments);
    this.router.on("routeDidChange", this.#markLanded);
    this.router.on("routeWillChange", this.#expire);
  }

  willDestroy() {
    super.willDestroy(...arguments);
    this.router.off("routeDidChange", this.#markLanded);
    this.router.off("routeWillChange", this.#expire);
  }

  /**
   * Focuses `element` when it is the new copy of the control that remembered `key`. Focus that
   * the new page or the user put somewhere else stays there.
   *
   * @param {string} key - The key the control remembered before it navigated.
   * @param {HTMLElement} element - The element of the new copy to focus.
   */
  claim(key, element) {
    if (key !== this.#pendingKey) {
      return;
    }
    this.#pendingKey = null;
    if (!document.activeElement || document.activeElement === document.body) {
      element.focus();
    }
  }

  /**
   * Remembers `key` so that the control's copy on the next page takes focus when it claims it.
   * Call it before navigating.
   *
   * @param {string} key - Names the control, the same on both pages.
   */
  focusAfterRouteChange(key) {
    this.#landed = false;
    this.#pendingKey = key;
  }
}
