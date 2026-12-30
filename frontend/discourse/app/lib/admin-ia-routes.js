// Spike: tabs can name routes that aren't loaded, e.g. the admin pages of a
// plugin that is turned off. The sidebar and the admin route hand over the
// router so both can leave those tabs out instead of breaking every page that
// links to them.
let routeLoaded = () => true;

export function setAdminIaRouter(router) {
  routeLoaded = (tab) => {
    try {
      router.urlFor(tab.route, ...(tab.routeModels ?? []));
      return true;
    } catch {
      return false;
    }
  };
}

// For tests.
export function resetAdminIaRouter() {
  routeLoaded = () => true;
}

// Core routes are always there; only plugin pages can be missing.
export function tabRouteLoaded(tab) {
  return !tab.route || !tab.plugin || routeLoaded(tab);
}
