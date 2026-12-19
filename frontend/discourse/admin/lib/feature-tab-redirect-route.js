import { service } from "@ember/service";
import { featureTabForRoute } from "discourse/admin/lib/admin-ia-feature-route";
import { adminRedirectTarget } from "discourse/admin/lib/admin-redirects";
import DiscourseRoute from "discourse/routes/discourse";

// Today's pages live in feature tabs: their routes only send the URL, with
// its query string, where the redirect map (admin-redirects.js) says, else
// to the tab named by `featureTab` (section, item, tab) or the tab that
// covers the route in the registry. Going by URL
// keeps params only the tab's lists read (e.g. a status filter) and opens
// the tab as the URL says, not with filters left from an earlier visit.
export default class FeatureTabRedirectRoute extends DiscourseRoute {
  @service router;

  featureTab = [];

  // For routes with pages no tab shows (a third-party login provider, a
  // category type): open a tab only if it shows this page, not one that
  // covers a parent route.
  ownPageOnly = false;

  // Params the tab reads that today's URL holds elsewhere (e.g. a path
  // segment), added to the query string.
  // eslint-disable-next-line no-unused-vars
  extraQueryParams(transition) {
    return {};
  }

  beforeModel(transition) {
    // A visited URL keeps its whole query string, params the route doesn't
    // declare included; a named transition only has the route's params
    // (objects, like staff action log filters, serialized as the route does).
    const query =
      transition.intent?.url?.split("?")[1] ??
      new URLSearchParams(
        Object.entries(transition.to.queryParams ?? {})
          .map(([key, value]) => [
            key,
            value === null || value === undefined || typeof value === "string"
              ? value
              : this.serializeQueryParam(value, key, typeof value),
          ])
          .filter(([, value]) => value !== null && value !== undefined)
      ).toString();
    const mapped = adminRedirectTarget(
      transition.intent?.url ?? withQuery(this.#urlOf(transition.to), query)
    );
    if (mapped) {
      this.router.replaceWith(mapped);
      return;
    }

    const featureTab = this.featureTab.length
      ? this.featureTab
      : coveringTab(transition.to, this.ownPageOnly);
    if (!featureTab) {
      return;
    }

    const params = new URLSearchParams(query);
    for (const [key, value] of Object.entries(
      this.extraQueryParams(transition)
    )) {
      if (value !== null && value !== undefined) {
        params.set(key, value);
      }
    }
    this.router.replaceWith(
      withQuery(`/admin/features/${featureTab.join("/")}`, params.toString())
    );
  }

  // The URL of a named transition, to look up in the redirect map.
  #urlOf(routeInfo) {
    const models = [];
    for (let info = routeInfo; info; info = info.parent) {
      models.unshift(
        ...(info.paramNames ?? []).map((name) => info.params[name])
      );
    }
    try {
      return this.router.urlFor(routeInfo.name, ...models);
    } catch {
      return "";
    }
  }
}

function withQuery(url, search) {
  return search ? `${url}?${search}` : url;
}

function coveringTab(routeInfo, ownPageOnly) {
  const found = featureTabForRoute(routeInfo);
  if (!found || (ownPageOnly && found.route !== routeInfo)) {
    return;
  }
  return [found.section.id, found.item.id, found.tab.id];
}
