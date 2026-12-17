// Spike: where a feature tab takes you. Tabs with settings render in place;
// the rest open the admin page that has that functionality today.

export function opensElsewhere(tab) {
  return !tab.hasSettings && Boolean(tab.route || tab.href);
}

export function firstTab(item) {
  return item.tabs.find((tab) => tab.hasSettings) ?? item.tabs[0];
}
