import { next, scheduleOnce } from "@ember/runloop";

// The page's own list, not the suggested topics under a topic.
const TOPIC_LIST = "#list-area .topic-list .topic-list-item";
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

  if (document.querySelector(TOPIC_LIST)) {
    // As pressing j does, so the row is read whole and j and k carry on.
    owner.lookup("service:keyboard-shortcuts").selectDown();
  } else if (document.querySelector(CATEGORY_LIST)) {
    document.querySelector(CATEGORY_LIST).focus();
  } else if (fromFilters) {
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

  if (movedByKeyboard) {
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
