// Spike: where a feature tab takes you. Tabs with settings or an embedded
// page render in place; the rest open the admin page that has that
// functionality today.
import { adminIaForm } from "discourse/admin/lib/admin-ia-forms";

function rendersInPlace(item, tab) {
  return tab.hasSettings || Boolean(adminIaForm(item, tab)?.embedsPage);
}

export function opensElsewhere(item, tab) {
  return !rendersInPlace(item, tab) && Boolean(tab.route || tab.href);
}

// A tab that renders in place but sends you to today's page for the rest
// (a "Manage …" button).
export function jumpsOut(item, tab) {
  return (
    rendersInPlace(item, tab) &&
    !adminIaForm(item, tab)?.embedsPage &&
    Boolean(tab.route || tab.href)
  );
}

// A feature opens on its first tab, even when that tab is a page elsewhere.
export function firstTab(item) {
  return item.tabs[0];
}
