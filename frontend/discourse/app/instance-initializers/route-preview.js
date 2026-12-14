import { scheduleOnce } from "@ember/runloop";
import { lookup } from "discourse/lib/service";
import ElementClassesService from "discourse/services/element-classes";

// Removes a server-rendered preview of the first route once the app has rendered that route,
// along with the layout classes the preview lists as its own.
export default {
  initialize(owner) {
    const preview = document.querySelector("[data-discourse-route-preview]");
    if (!preview) {
      return;
    }

    const router = owner.lookup("service:router");
    const reveal = () => {
      const { htmlClasses, bodyClasses } = preview.dataset;
      preview.remove();
      const elementClasses = lookup(owner, ElementClassesService);
      for (const [element, classes] of [
        [document.documentElement, htmlClasses],
        [document.body, bodyClasses],
      ]) {
        if (classes) {
          elementClasses.removeUnusedClasses(element, classes.split(" "));
        }
      }
    };
    const onRouteChange = (transition) => {
      if (transition.isAborted || transition.isIntermediate) {
        return;
      }
      router.off("routeDidChange", onRouteChange);
      scheduleOnce("afterRender", null, reveal);
    };
    router.on("routeDidChange", onRouteChange);
  },
};
