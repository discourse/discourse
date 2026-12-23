import { recentOnHome } from "discourse/admin/components/admin-history";
import { featureUrl, tabUrl } from "discourse/admin/lib/admin-ia-destination";
import {
  adminIaSections,
  visibleAdminIaSections,
} from "discourse/admin/lib/admin-ia-registry";
import { toggleSettingFor } from "discourse/lib/admin-ia-sections";
import { ajax } from "discourse/lib/ajax";
import { withoutPrefix } from "discourse/lib/get-url";
import { i18n } from "discourse-i18n";

const MAX_NEW_FEATURES = 6;
const URL = "/admin/features/explore";

const key = (name) => `admin.new_navigation.explore.${name}`;

// The feature, or the tab of one, that `setting` switches on and off.
function featureForSetting(setting) {
  for (const section of adminIaSections()) {
    for (const item of section.items.filter((i) => !i.shortcut)) {
      if (toggleSettingFor(item.id) === setting) {
        return {
          id: item.id,
          name: item.name,
          url: featureUrl(item),
          item,
          tabs: item.tabs,
        };
      }
      const tab = item.tabs?.find(
        (t) => toggleSettingFor(item.id, t.id) === setting
      );
      if (tab) {
        return {
          id: `${item.id}/${tab.id}`,
          name: `${item.name} › ${tab.name}`,
          url: `/admin/features/${item.id}/${tab.id}`,
          item,
          tabs: [tab],
        };
      }
    }
  }
}

function setupPage() {
  return {
    id: "setup_wizard",
    url: "/wizard",
    icon: "wand-magic",
    title: i18n(key("setup_wizard.title")),
    description: i18n(key("setup_wizard.description")),
  };
}

// A feature that's off, and what about this site speaks for it.
function suggestedFeaturePage({ setting, reason, count, name }) {
  const feature = featureForSetting(setting);
  return (
    feature && {
      ...feature,
      icon: feature.item.icon,
      title: i18n(key("feature.title"), { name: feature.name }),
      description: i18n(key(`feature.${reason}`), { count, name }),
    }
  );
}

// Features marked new (`is_new`) that this staff member can use.
function newFeaturePages(user) {
  return visibleAdminIaSections(user)
    .flatMap((section) => section.items)
    .filter((item) => item.isNew && !item.shortcut)
    .map((item) => ({
      id: item.id,
      url: featureUrl(item),
      title: item.name,
      icon: item.icon,
      description: item.description,
      item,
      tabs: item.tabs,
    }));
}

// Whether one of the feature's pages is in `recent`, wherever its tabs open.
function isRecent({ id, item, tabs }, recent, router) {
  if (!item) {
    return false;
  }
  const pages = [
    `/admin/features/${id}`,
    ...tabs.map((tab) => withoutPrefix(tabUrl(item, tab, router))),
  ];
  return recent.some(({ url }) => {
    const path = url.split("?")[0];
    return pages.some((page) => path === page || path.startsWith(`${page}/`));
  });
}

const alternate = (a, b) =>
  Array.from({ length: Math.max(a.length, b.length) }, (_, i) => [a[i], b[i]])
    .flat()
    .filter(Boolean);

/**
 * What Explore lists, first to last: finishing the setup, then features to
 * try: those the site has a use for (see AdminFeatureSuggestions) and new
 * ones, in turn. Leaves out what this staff member saw enough of
 * (`rotated_out`, see AdminExploreImpression) or has in Recent on Home.
 *
 * @param {{ suggestions: Array<Object>, rotated_out: Array<string> }} data
 * @param {{ user: Object, visits: Array<Object>, router: Object }} viewer
 * @returns {Array<Object>} pages for AdminFeatureTile
 */
export function exploreList(
  { suggestions = [], rotated_out = [] },
  { user, visits, router }
) {
  const recent = recentOnHome(visits);
  const current = (page) =>
    page && !rotated_out.includes(page.id) && !isRecent(page, recent, router);

  const setup = suggestions
    .filter(({ kind }) => kind === "setup_wizard")
    .map(setupPage)
    .filter(current);
  const useful = suggestions
    .filter(({ kind }) => kind === "feature")
    .map(suggestedFeaturePage)
    .filter(current);
  const fresh = newFeaturePages(user)
    .filter(current)
    .filter(({ id }) => !useful.some((page) => page.id === id))
    .slice(0, MAX_NEW_FEATURES);

  return [...setup, ...alternate(useful, fresh)];
}

// None when they can't load, so Explore still shows new features.
async function loadSuggestions() {
  try {
    return await ajax(`${URL}.json`);
  } catch {
    return {};
  }
}

async function record(action, data) {
  try {
    await ajax(`${URL}/${action}.json`, { type: "POST", data });
  } catch {
    // The suggestion just stays a little longer.
  }
}

/**
 * Loads Explore's list for display, and counts what it returns as seen.
 *
 * @param {{ user: Object, history: Object, router: Object, limit?: number }} options
 * @returns {Promise<Array<Object>>}
 */
export async function loadExplorePages({ user, history, router, limit }) {
  const data = loadSuggestions();
  try {
    await history.load();
  } catch {
    // Recent activity says why it can't load.
  }
  const pages = exploreList(await data, {
    user,
    visits: history.visits,
    router,
  }).slice(0, limit);
  if (pages.length) {
    record("seen", { suggestions: pages.map(({ id }) => id) });
  }
  return pages;
}

export function recordExploreClick({ id }) {
  record("clicked", { suggestion: id });
}
