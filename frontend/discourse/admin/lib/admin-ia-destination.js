// Where a feature tab takes you. Tabs with settings or a component of their
// own (an Overview) render in place; the rest open the admin page that has
// that functionality today.
import { featurePath } from "discourse/admin/lib/admin-ia-feature-route";
import { adminIaForm } from "discourse/admin/lib/admin-ia-forms";
import getURL from "discourse/lib/get-url";

// `settingsPage`: the tab's page is where its settings are edited (a plugin's
// own editor), so the tab opens it instead of listing them.
export function rendersInPlace(tab) {
  return !tab.settingsPage && Boolean(tab.hasSettings);
}

// The tab shows its settings or a page of its own (an embedded list, an
// Overview) where it is, or stands in for today's page (`replacesPage`).
export function showsInPlace(item, tab) {
  const form = adminIaForm(item, tab);
  return rendersInPlace(tab) || Boolean(form?.embedsPage || form?.replacesPage);
}

export function opensElsewhere(item, tab) {
  return !showsInPlace(item, tab) && Boolean(tab.route || tab.href);
}

/**
 * The URL a tab opens: its page elsewhere, or its place in the feature. Null
 * when its page's route is missing (a plugin that's off).
 *
 * @param {object} item - The feature, from the registry.
 * @param {object} tab - One of its tabs.
 * @param {object} router - The router service.
 * @returns {string|null}
 */
export function tabUrl(item, tab, router) {
  if (!opensElsewhere(item, tab)) {
    return getURL(featurePath(item.id, tab.id));
  }
  try {
    return tab.href
      ? getURL(tab.href)
      : router.urlFor(tab.route, ...(tab.routeModels ?? []));
  } catch {
    return null;
  }
}

/**
 * What a tab is, of the kinds the team agreed: `overview`, `ui` (a
 * purpose-built page, embedded or its own), `form` (a purpose-built form),
 * `simple_form` or `dense_list` (an Advanced tab: the feature's settings its
 * other tabs leave out). `stub` (coming soon) and `link` (settings in place
 * and a button to today's page) are kept while any remain.
 *
 * @param {object} item - The feature, from the registry.
 * @param {object} tab - One of its tabs.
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
  const form = adminIaForm(item, tab);
  if (form) {
    return form.isForm ? "form" : "ui";
  }
  return tab.route || tab.href ? "link" : "simple_form";
}

// A feature opens on its first tab, even when that tab is a page elsewhere.
export function firstTab(item) {
  return item.tabs[0];
}

// A tab whose page is outside the admin (/logs, /sidekiq, /wizard): its link
// says so with an arrow, like shortcuts.
export function leavesAdmin(tab) {
  return Boolean(tab?.href) && !tab.href.startsWith("/admin");
}
