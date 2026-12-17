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

export function firstTab(item) {
  return item.tabs.find((tab) => rendersInPlace(item, tab)) ?? item.tabs[0];
}
