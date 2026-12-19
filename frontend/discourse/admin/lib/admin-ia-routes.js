// Tabs can name routes that aren't loaded, e.g. the admin pages of a
// plugin that is turned off, or a page of the new navigation not built yet.
// The new navigation's routes hand over the router so the registry can leave
// those tabs out instead of breaking every page that links to them.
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

export function tabRouteLoaded(tab) {
  return !tab.route || routeLoaded(tab);
}
