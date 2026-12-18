// Spike: where a feature and its tabs take you. Tabs with settings or an
// embedded page render in place; the rest open the admin page that has that
// functionality today.
import { adminIaForm } from "discourse/admin/lib/admin-ia-forms";
import getURL from "discourse/lib/get-url";

function rendersInPlace(item, tab) {
  return tab.hasSettings || Boolean(adminIaForm(item, tab)?.embedsPage);
}

export function opensElsewhere(item, tab) {
  return !rendersInPlace(item, tab) && Boolean(tab.route || tab.href);
}

export function featureUrl(sectionId, item) {
  return getURL(`/admin/features/${sectionId}/${item.id}`);
}

function todaysUrl(router, tab) {
  return tab.href
    ? getURL(tab.href)
    : router.urlFor(tab.route, ...(tab.routeModels ?? []));
}

// A tab's link: its place in the feature's page, or today's page.
export function featureTabHref(router, sectionId, item, tab) {
  return opensElsewhere(item, tab)
    ? todaysUrl(router, tab)
    : `${featureUrl(sectionId, item)}/${tab.id}`;
}

// A product has no page of its own yet: it opens its admin page of today.
export function productTab(item) {
  return item.tabs.find((tab) => tab.route || tab.href);
}

export function productUrl(router, item) {
  const tab = productTab(item);
  return tab && todaysUrl(router, tab);
}
