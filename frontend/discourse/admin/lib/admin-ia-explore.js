import { tabUrl } from "discourse/admin/lib/admin-ia-destination";
import { featurePath } from "discourse/admin/lib/admin-ia-feature-route";
import { toggleSettingFor } from "discourse/admin/lib/admin-ia-plugin-features";
import {
  adminIaSections,
  visibleAdminIaSections,
} from "discourse/admin/lib/admin-ia-registry";
import { ajax } from "discourse/lib/ajax";
import { withoutPrefix } from "discourse/lib/get-url";
import { i18n } from "discourse-i18n";

const MAX_NEW_FEATURES = 6;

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

// The server's suggestions; none when they can't load, so Explore still shows
// new features.
export async function loadExploreSuggestions() {
  try {
    return (await ajax("/admin/features/explore.json")).suggestions;
  } catch {
    return [];
  }
}

// Whether one of the feature's pages is among `visits`, wherever its tabs open.
function opened(item, visits, router) {
  const pages = [
    featurePath(item.id),
    ...item.tabs.map((tab) => tabUrl(item, tab, router)),
  ]
    .filter(Boolean)
    .map(withoutPrefix);
  return visits.some(({ url }) => {
    const path = url.split("?")[0];
    return pages.some((page) => path === page || path.startsWith(`${page}/`));
  });
}

// Features marked new (`is_new`) that this staff member can use and hasn't
// opened in the 30 days their history covers.
function newFeaturePages({ user, visits, router }) {
  return visibleAdminIaSections(user)
    .flatMap((section) => section.items)
    .filter(
      (item) => item.isNew && !item.shortcut && !opened(item, visits, router)
    )
    .map((item) => ({
      url: featurePath(item.id),
      title: item.name,
      icon: item.icon,
      description: item.description,
    }));
}

/**
 * What Explore lists, first to last: the server's suggestions (see
 * Admin::FeaturePagesController#explore), then new features not opened yet. Home
 * shows the first few.
 *
 * @param {Array<Object>} suggestions
 * @param {{ user: Object, visits: Array<Object>, router: Object }} viewer
 * @returns {Array<Object>} pages for AdminFeatureTile
 */
export function exploreList(suggestions, viewer) {
  return [
    ...explorePages(suggestions),
    ...newFeaturePages(viewer).slice(0, MAX_NEW_FEATURES),
  ];
}
