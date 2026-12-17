import { adminIaSections } from "discourse/admin/lib/admin-ia-registry";
import { toggleSettingFor } from "discourse/admin/lib/admin-ia-toggles";
import { i18n } from "discourse-i18n";

function featureForSetting(setting) {
  for (const section of adminIaSections()) {
    for (const item of section.items.filter((i) => !i.shortcut)) {
      const url = `/admin/features/${section.id}/${item.id}`;
      if (toggleSettingFor(item.id) === setting) {
        return { name: item.name, icon: item.icon, url };
      }
      const tab = item.tabs?.find(
        (t) => toggleSettingFor(item.id, t.id) === setting
      );
      if (tab) {
        return {
          name: `${item.name} › ${tab.name}`,
          icon: item.icon,
          url: `${url}/${tab.id}`,
        };
      }
    }
  }
}

const key = (name) => `admin.new_navigation.explore.${name}`;

const PAGES = {
  setup_wizard: () => ({
    url: "/wizard",
    icon: "wand-magic",
    title: i18n(key("setup_wizard.title")),
    description: i18n(key("setup_wizard.description")),
  }),
  review_backlog: ({ count }) => ({
    url: "/review",
    icon: "flag",
    title: i18n(key("review_backlog.title"), { count }),
    description: i18n(key("review_backlog.description")),
  }),
  searches_without_results: ({ terms }) => ({
    url: "/admin/logs/search_logs",
    icon: "magnifying-glass",
    title: i18n(key("searches_without_results.title")),
    description: terms.map((term) => `“${term}”`).join(", "),
  }),
  feature_off: ({ setting }) => {
    const feature = featureForSetting(setting);
    return (
      feature && {
        url: feature.url,
        icon: feature.icon,
        title: i18n(key("feature_off.title"), { name: feature.name }),
        description: i18n(key("feature_off.description")),
      }
    );
  },
};

// Spike: Explore tiles from the server's rule-based suggestions. Unknown
// kinds and settings the registry doesn't place are skipped.
export function explorePages(suggestions) {
  return suggestions
    .map((suggestion) => PAGES[suggestion.kind]?.(suggestion))
    .filter(Boolean);
}
