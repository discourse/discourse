// Where a feature tab takes you. Tabs with settings or a component of their
// own (an Overview) render in place; the rest open the admin page that has
// that functionality today.
import { adminIaForm } from "discourse/admin/lib/admin-ia-forms";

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
 * What a tab is, of the kinds the team agreed: `overview`, `ui` (a
 * purpose-built page, embedded or its own), `form` (a purpose-built form) or
 * `simple_form`. `stub` (coming soon) and `link` (settings in place and a
 * button to today's page) are kept while any remain. The dense list is All
 * settings, not a tab.
 *
 * @param {object} item - The feature, from the registry.
 * @param {object} tab - One of its tabs.
 * @returns {"overview"|"ui"|"form"|"simple_form"|"stub"|"link"}
 */
export function adminTabKind(item, tab) {
  if (tab.stub) {
    return "stub";
  }
  if (tab.overview) {
    return "overview";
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
