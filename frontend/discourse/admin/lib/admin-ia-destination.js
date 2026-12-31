// Spike: where a feature tab takes you. Tabs with settings or an embedded
// page render in place; the rest open the admin page that has that
// functionality today.
import {
  adminIaForm,
  replacesPage,
  showsSimpleForm,
} from "discourse/admin/lib/admin-ia-forms";
import { toggleSettingFor } from "discourse/lib/admin-ia-sections";
import getURL from "discourse/lib/get-url";

// `settingsPage`: the tab's page is where its settings are edited (a plugin's
// own editor), so the tab opens it instead of listing them.
function rendersInPlace(item, tab) {
  if (tab.settingsPage) {
    return false;
  }
  return tab.hasSettings || replacesPage(adminIaForm(item, tab));
}

export function opensElsewhere(item, tab) {
  return !rendersInPlace(item, tab) && Boolean(tab.route || tab.href);
}

// A tab that renders in place but sends you to today's page for the rest
// (a "Manage …" button).
export function jumpsOut(item, tab) {
  return (
    rendersInPlace(item, tab) &&
    !replacesPage(adminIaForm(item, tab)) &&
    Boolean(tab.route || tab.href)
  );
}

/**
 * What a tab is, of the kinds the team agreed (posts 104, 116): `overview`,
 * `ui` (a purpose-built page, embedded or its own), `form` (a purpose-built
 * form), `simple_form` or `dense_list` (the Advanced tab). `stub` (coming
 * soon) and `link` (a button to today's page) are kept while any remain.
 *
 * @param {Object} item
 * @param {Object} tab
 * @returns {"overview"|"ui"|"form"|"simple_form"|"dense_list"|"stub"|"link"}
 */
export function adminTabKind(item, tab) {
  if (tab.stub) {
    return "stub";
  }
  if (tab.overview) {
    return "overview";
  }
  if (tab.advanced) {
    return "dense_list";
  }
  if (opensElsewhere(item, tab)) {
    return "ui";
  }
  if (jumpsOut(item, tab)) {
    return "link";
  }
  const form = adminIaForm(item, tab);
  if (form?.component) {
    return form.embedsPage && !form.isForm ? "ui" : "form";
  }
  return showsSimpleForm(item, tab) ? "simple_form" : "dense_list";
}

// The tab a feature's links open, even when that tab is a page elsewhere.
export function firstTab(item) {
  return item.tabs[0];
}

// The tab a feature opens for someone who knows it: once it's on and set up, a
// tab that only sets it up isn't where they're going. `toggles` is the
// admin-feature-toggles service.
export function usedFirstTab(item, toggles) {
  const [first, second] = item.tabs;
  return first?.setupOnly &&
    second &&
    toggles.isSetUp(toggleSettingFor(item.id))
    ? second
    : first;
}

// A link that opens a feature names its first tab: /admin/features/:feature on
// its own is the page of its tabs as cards.
export function featureUrl(item) {
  return `/admin/features/${item.id}/${firstTab(item).id}`;
}

// Where a link to a tab goes: its place in the feature, or the page it opens.
export function tabUrl(item, tab, router) {
  if (opensElsewhere(item, tab)) {
    return tab.href
      ? getURL(tab.href)
      : router.urlFor(tab.route, ...(tab.routeModels ?? []));
  }
  return getURL(`/admin/features/${item.id}/${tab.id}`);
}

// A tab whose page is outside the admin (/logs, /sidekiq, /wizard): its link
// says so with an arrow, like shortcuts.
export function leavesAdmin(tab) {
  return Boolean(tab?.href) && !tab.href.startsWith("/admin");
}
