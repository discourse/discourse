import { registerDestructor } from "@ember/destroyable";
import { schedule } from "@ember/runloop";
import { SCROLL_KEY } from "discourse/services/discourse-connect-login-popup";

export default {
  after: "inject-objects",

  initialize(owner) {
    const settings = owner.lookup("service:site-settings");
    if (
      !settings.enable_discourse_connect ||
      !settings.discourse_connect_login_popup
    ) {
      return;
    }
    let position;
    try {
      position = JSON.parse(sessionStorage.getItem(SCROLL_KEY));
      sessionStorage.removeItem(SCROLL_KEY);
    } catch {}
    if (!position || !owner.lookup("service:current-user")) {
      return;
    }
    const router = owner.lookup("service:router");
    router.one("routeDidChange", () => {
      schedule("afterRender", () => {
        const topicRoute = router.currentRoute?.find(
          (route) => route.name === "topic"
        );
        // Topic post windows change pixel offsets; let core position the post.
        if (topicRoute && topicRoute.attributes?.posts_count !== 1) {
          return;
        }
        if (
          position.url === window.location.href &&
          Date.now() - position.at < 60_000
        ) {
          restorePosition(owner, router, position);
        }
      });
    });
  },
};

function restorePosition(owner, router, position) {
  let stopped = false;
  let observer;
  const interactions = ["wheel", "touchstart", "pointerdown", "keydown"];
  const stop = () => {
    if (stopped) {
      return;
    }
    stopped = true;
    observer?.disconnect();
    clearTimeout(timeout);
    router.off("routeWillChange", stop);
    for (const event of interactions) {
      document.removeEventListener(event, stop, true);
    }
  };
  const restore = () => {
    if (stopped) {
      return;
    }
    if (window.location.href !== position.url) {
      stop();
      return;
    }
    // Async page content can initially clamp scrollTo to the top. Wait only
    // until the saved position is reachable, never beyond user interaction.
    if (
      document.documentElement.scrollHeight > window.innerHeight ||
      position.y === 0
    ) {
      window.scrollTo(position.x, position.y);
      if (Math.abs(window.scrollY - position.y) <= 1) {
        stop();
      }
    }
  };
  const timeout = setTimeout(stop, 5000);
  for (const event of interactions) {
    document.addEventListener(event, stop, { capture: true, passive: true });
  }
  router.on("routeWillChange", stop);
  registerDestructor(owner, stop);
  if (typeof ResizeObserver !== "undefined") {
    observer = new ResizeObserver(restore);
    observer.observe(document.body);
  }
  restore();
}
