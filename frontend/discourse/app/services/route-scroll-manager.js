import { cancel, schedule } from "@ember/runloop";
import Service, { service } from "@ember/service";
import { bind } from "discourse/lib/decorators";
import { isTesting } from "discourse/lib/environment";
import { disableImplicitInjections } from "discourse/lib/implicit-injections";
import discourseLater from "discourse/lib/later";

const STORE_KEY = Symbol("scroll-location");
const CONTENT_TIMEOUT_MS = 5000;
const USER_EVENTS = ["keydown", "pointerdown", "touchmove", "wheel"];

/**
 * This service is responsible for managing scroll position when transitioning.
 * When visiting a new route, this service will scroll to the top of the page.
 * When returning to a previously-visited route via the browser back button,
 * this service will scroll to the previous scroll position.
 *
 * To opt-out of the behaviour, individual routes can add a scrollOnTransition
 * boolean to their RouteInfo metadata using Ember's `buildRouteInfoMetadata` hook.
 *
 * Routes whose pages load their content after the transition can add
 * `restoreScrollOnceLoaded: true`: going back then waits for the page to be long enough.
 */
@disableImplicitInjections
export default class RouteScrollManager extends Service {
  @service router;
  @service historyStore;

  scrollElement = isTesting()
    ? document.getElementById("ember-testing-container")
    : document.scrollingElement;

  #contentObserver;
  #contentTimer;

  init() {
    super.init(...arguments);
    this.router.on("routeDidChange", this.routeDidChange);
    this.router.on("routeWillChange", this.routeWillChange);
  }

  willDestroy() {
    this.stopWaiting();
    this.router.off("routeDidChange", this.routeDidChange);
    this.router.off("routeWillChange", this.routeWillChange);
  }

  @bind
  routeWillChange() {
    this.historyStore.set(STORE_KEY, [
      this.scrollElement.scrollLeft,
      this.scrollElement.scrollTop,
    ]);
  }

  @bind
  routeDidChange(transition) {
    if (transition.isAborted) {
      return;
    }

    this.stopWaiting();

    if (!this.#shouldScroll(transition.to)) {
      return;
    }

    const scrollLocation = this.historyStore.get(STORE_KEY) || [0, 0];
    const waitForContent =
      this.historyStore.isPoppedState &&
      this.#metadata(transition.to, "restoreScrollOnceLoaded");

    schedule("afterRender", () => {
      this.scrollElement.scrollTo(...scrollLocation);
      if (waitForContent) {
        this.#scrollOnceLoaded(scrollLocation);
      }
    });
  }

  @bind
  stopWaiting() {
    this.#contentObserver?.disconnect();
    cancel(this.#contentTimer);
    USER_EVENTS.forEach((name) =>
      window.removeEventListener(name, this.stopWaiting)
    );
  }

  // Follows the page as it grows, until it reaches the position or the user
  // does something.
  #scrollOnceLoaded([left, top]) {
    const isReached = () => this.scrollElement.scrollTop >= Math.floor(top);
    if (this.isDestroying || isReached()) {
      return;
    }

    this.#contentObserver = new ResizeObserver(() => {
      this.scrollElement.scrollTo(left, top);
      if (isReached()) {
        this.stopWaiting();
      }
    });
    this.#contentObserver.observe(document.body);
    this.#contentTimer = discourseLater(this.stopWaiting, CONTENT_TIMEOUT_MS);
    USER_EVENTS.forEach((name) =>
      window.addEventListener(name, this.stopWaiting, { passive: true })
    );
  }

  #shouldScroll(routeInfo) {
    return this.#metadata(routeInfo, "scrollOnTransition") ?? true;
  }

  #metadata(routeInfo, key) {
    // Leafmost route has priority
    for (let route = routeInfo; route; route = route.parent) {
      if (typeof route.metadata?.[key] === "boolean") {
        return route.metadata[key];
      }
    }
  }
}
