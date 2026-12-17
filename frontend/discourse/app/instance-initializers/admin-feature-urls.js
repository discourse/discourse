import HistoryLocation from "@ember/routing/history-location";
import NoneLocation from "@ember/routing/none-location";
import {
  featureDetailUrl,
  legacyDetailUrl,
} from "discourse/admin/lib/admin-ia-feature-route";
import DiscourseURL from "discourse/lib/url";

// Spike (`admin_new_navigation`): for admins, detail pages of embedded tabs
// read as children of the tab, e.g. /admin/users/1/sam is shown and linked
// as /admin/features/people/users/all-users/1/sam. Routes and templates stay
// today's; only how their URLs are spelled changes. Incoming feature URLs
// are rewritten back (see the unknown route).
function withFeatureUrls(Location, toFeatureUrl) {
  return class extends Location {
    formatURL(url) {
      return super.formatURL(toFeatureUrl(url));
    }

    setURL(path) {
      super.setURL(toFeatureUrl(path));
    }
  };
}

export default {
  after: "url-redirects",

  initialize(owner) {
    const currentUser = owner.lookup("service:current-user");
    const siteSettings = owner.lookup("service:site-settings");
    if (!currentUser?.admin || !siteSettings.admin_new_navigation) {
      return;
    }

    const router = owner.lookup("service:router");
    const recognize = (path) => {
      try {
        return router.recognize(router.rootURL.replace(/\/$/, "") + path);
      } catch {
        return null;
      }
    };
    const toFeatureUrl = (url) => featureDetailUrl(url, recognize);

    DiscourseURL.rewrite(/^\/admin\/features\/.+/, (path) =>
      legacyDetailUrl(path)
    );
    owner.register(
      "location:history",
      withFeatureUrls(HistoryLocation, toFeatureUrl)
    );
    owner.register(
      "location:none",
      withFeatureUrls(NoneLocation, toFeatureUrl)
    );

    // The location formats a hard-loaded URL before routes can be recognized,
    // so spell today's URL under the tab once the first transition is done.
    const onFirstRoute = () => {
      router.off("routeDidChange", onFirstRoute);
      // eslint-disable-next-line ember/no-private-routing-service -- only the location can rewrite the address bar
      owner.lookup("router:main").location.replaceURL?.(router.currentURL);
    };
    router.on("routeDidChange", onFirstRoute);
  },
};
