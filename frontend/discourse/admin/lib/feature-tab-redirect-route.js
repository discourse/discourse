import { service } from "@ember/service";
import { adminRedirectTarget } from "discourse/admin/lib/admin-redirects";
import DiscourseRoute from "discourse/routes/discourse";

// Today's pages that moved: their routes only send the URL, with its query
// string, where the redirect map (admin-redirects.js) says. Going by URL
// keeps params only the new page reads (e.g. a status filter) and opens it
// as the URL says, not with filters left from an earlier visit. A URL the
// map doesn't list (a third-party login provider, a category type) stays.
export default class FeatureTabRedirectRoute extends DiscourseRoute {
  @service router;

  beforeModel(transition) {
    const target = adminRedirectTarget(
      transition.intent?.url ?? this.#urlOf(transition.to)
    );
    if (target) {
      this.router.replaceWith(target);
    }
  }

  // A visited URL keeps its whole query string, params the route doesn't
  // declare included; a named transition only has the route's params
  // (objects, like staff action log filters, serialized as the route does).
  #urlOf(routeInfo) {
    const models = [];
    for (let info = routeInfo; info; info = info.parent) {
      models.unshift(
        ...(info.paramNames ?? []).map((name) => info.params[name])
      );
    }
    let url;
    try {
      url = this.router.urlFor(routeInfo.name, ...models);
    } catch {
      return "";
    }
    const query = new URLSearchParams(
      Object.entries(routeInfo.queryParams ?? {})
        .map(([key, value]) => [
          key,
          value === null || value === undefined || typeof value === "string"
            ? value
            : this.serializeQueryParam(value, key, typeof value),
        ])
        .filter(([, value]) => value !== null && value !== undefined)
    ).toString();
    return query ? `${url.split("?")[0]}?${query}` : url.split("?")[0];
  }
}
