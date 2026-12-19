// Where a feature tab takes you. Tabs with settings render in place; the rest
// open the admin page that has that functionality today.

// `settingsPage`: the tab's page is where its settings are edited (a plugin's
// own editor), so the tab opens it instead of listing them.
export function rendersInPlace(tab) {
  return !tab.settingsPage && Boolean(tab.hasSettings);
}

export function opensElsewhere(item, tab) {
  return !rendersInPlace(tab) && Boolean(tab.route || tab.href);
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
