// Spike: where a feature tab takes you. Tabs with settings or an embedded
// page render in place; the rest open the admin page that has that
// functionality today.
import { adminIaForm, replacesPage } from "discourse/admin/lib/admin-ia-forms";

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

// A feature opens on its first tab, even when that tab is a page elsewhere.
export function firstTab(item) {
  return item.tabs[0];
}

// A tab whose page is outside the admin (/logs, /sidekiq, /wizard): its link
// says so with an arrow, like shortcuts.
export function leavesAdmin(tab) {
  return Boolean(tab?.href) && !tab.href.startsWith("/admin");
}
