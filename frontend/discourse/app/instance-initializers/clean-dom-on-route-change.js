import { next, scheduleOnce } from "@ember/runloop";

const CATEGORY_LIST = "#list-area .category-list .category-title-link";

let focusedBeforeTransition;
let movedFromFilters = false;
let movedByKeyboard = false;

function _keyPressed() {
  movedByKeyboard = true;
}

function _pointerPressed() {
  movedByKeyboard = false;
}

function _landFocus(owner, fromFilters) {
  // The new page placed focus itself, such as on the topic last visited.
  const { activeElement } = document;
  if (activeElement && activeElement !== document.body) {
    return;
  }

  // Coming back, return to the link that was used to leave, wherever it is.
  const historyStore = owner.lookup("service:history-store");
  const lastHref = historyStore.isPoppedState && historyStore.get("lastHref");
  if (lastHref) {
    const link = [...document.querySelectorAll("#main-outlet a[href]")].find(
      (element) => element.getAttribute("href") === lastHref
    );
    if (link) {
      link.focus();
      return;
    }
  }

  // The categories page's own list comes before the topics beside it.
  if (document.querySelector(CATEGORY_LIST)) {
    document.querySelector(CATEGORY_LIST).focus();
    return;
  }

  // Wherever j works, start where its first press would: the first item in
  // view, so a list starts on its first item and a topic on the post it
  // opened at. The item is read whole, and j and k carry on from it.
  owner.lookup("service:keyboard-shortcuts").selectDown();
  if (document.activeElement !== document.body) {
    return;
  }

  if (fromFilters) {
    // An empty list: stay on the filter rather than drop focus. The filters
    // are drawn afresh, so it is the one now marked current.
    document
      .querySelector(".navigation-container [aria-current='page']")
      ?.focus();
  }
}

function _clean(transition) {
  if (window.MiniProfiler && transition.from) {
    window.MiniProfiler.pageTransition();
  }

  // Close some elements that may be open
  document.querySelectorAll("header ul.icons li").forEach((element) => {
    element.classList.remove("active");
  });

  document.querySelectorAll(`[data-toggle="dropdown"]`).forEach((element) => {
    element.parentElement.classList.remove("open");
  });

  // Close PhotoSwipe
  window.pswp?.close();

  // Remove focus from the link that triggered navigation, but keep focus the
  // new page set deliberately (e.g. on a linked post)
  const fromFilters = movedFromFilters;
  const { activeElement } = document;
  if (
    activeElement === focusedBeforeTransition &&
    !activeElement.classList.contains("no-blur")
  ) {
    activeElement.blur();
  }
  focusedBeforeTransition = null;

  // A page opened fresh starts on its list too, on desktop, where j and k
  // work. Moves within the site do so only for keyboard users.
  const openedFresh =
    !transition.from && this.lookup("service:site").desktopView;
  if (movedByKeyboard || openedFresh) {
    // After the page's own focus, which also waits for the next run loop.
    next(() => _landFocus(this, fromFilters));
  }

  this.lookup("route:application").send("closeModal");

  this.lookup("service:app-events").trigger("dom:clean");
  this.lookup("service:document-title").updateContextCount(0);
}

export default {
  after: "inject-objects",

  initialize(owner) {
    document.addEventListener("keydown", _keyPressed, true);
    document.addEventListener("pointerdown", _pointerPressed, true);

    const router = owner.lookup("service:router");

    router.on("routeWillChange", () => {
      focusedBeforeTransition = document.activeElement;

      // Remembered with the page being left, for Back to return to.
      const link = focusedBeforeTransition?.closest("#main-outlet a[href]");
      if (movedByKeyboard && link) {
        owner
          .lookup("service:history-store")
          .set("lastHref", link.getAttribute("href"));
      }

      movedFromFilters = !!focusedBeforeTransition?.closest(
        ".navigation-container"
      );
    });

    router.on("routeDidChange", (transition) => {
      if (transition.isAborted) {
        return;
      }

      scheduleOnce("afterRender", owner, _clean, transition);
    });
  },

  teardown() {
    document.removeEventListener("keydown", _keyPressed, true);
    document.removeEventListener("pointerdown", _pointerPressed, true);
    movedByKeyboard = false;
  },
};
