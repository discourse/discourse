import { featurePath } from "discourse/admin/lib/admin-ia-feature-route";
import { toggleSettingFor } from "discourse/admin/lib/admin-ia-plugin-features";
import { adminIaSections } from "discourse/admin/lib/admin-ia-registry";
import { i18n } from "discourse-i18n";

function featureForSetting(setting) {
  for (const section of adminIaSections()) {
    for (const item of section.items.filter((i) => !i.shortcut)) {
      if (toggleSettingFor(item.id) === setting) {
        return { name: item.name, icon: item.icon, url: featurePath(item.id) };
      }
      const tab = item.tabs?.find(
        (t) => toggleSettingFor(item.id, t.id) === setting
      );
      if (tab) {
        return {
          name: `${item.name} › ${tab.name}`,
          icon: item.icon,
          url: featurePath(item.id, tab.id),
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

// Explore tiles from the server's rule-based suggestions. Unknown
// kinds and settings the registry doesn't place are skipped.
export function explorePages(suggestions) {
  return suggestions
    .map((suggestion) => PAGES[suggestion.kind]?.(suggestion))
    .filter(Boolean);
}
