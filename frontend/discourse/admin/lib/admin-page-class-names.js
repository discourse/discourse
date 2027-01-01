import { dasherize } from "@ember/string";
import { todaysRoute } from "discourse/admin/lib/admin-detail-routes";

const UNNAMED = ["admin", "application", "index", "loading", "show"];

function classNames(segments) {
  return segments
    .filter((segment) => !UNNAMED.includes(segment))
    .map((segment) => dasherize(segment));
}

/**
 * The classes an admin page's styles are scoped to, from its route's names
 * (`adminUsers`, `adminUsersList`, `show`: `admin-users admin-users-list`),
 * for showing the page somewhere else.
 *
 * @param {object} router - The router service.
 * @param {string} [route]
 * @param {Array} [models]
 * @returns {Array<string>}
 */
export function pageClassNames(router, route, models = []) {
  const segments = [];
  let info = route && router.recognize(router.urlFor(route, ...models));
  for (; info; info = info.parent) {
    segments.unshift(info.localName);
  }
  return classNames(segments);
}

/**
 * The classes of the open page. A detail page under a feature tab has those
 * of today's page, which core's styles and themes know.
 *
 * @param {object} router - The router service.
 * @returns {Array<string>|undefined}
 */
export function currentPageClassNames(router) {
  const { currentRoute } = router;
  const today = todaysRoute(currentRoute?.name);
  if (today) {
    // Which record it is doesn't matter, and its params can be missing while
    // it opens from a model.
    const models = currentRoute.paramNames.map(() => "any");
    return pageClassNames(router, today, models);
  }
  return classNames(router._router?.currentPath?.split(".") ?? []);
}
