import { featureUrl } from "discourse/admin/lib/admin-ia-destination";
import {
  adminIaSections,
  featurePath,
  tabSettings,
} from "discourse/admin/lib/admin-ia-registry";
import { adminIaGroupOf, adminIaOutline } from "discourse/lib/admin-ia-groups";
import {
  adminIaHiddenItems,
  findFeatureIn,
} from "discourse/lib/admin-ia-sections";
import { i18n } from "discourse-i18n";

// Spike: All settings mirrors the navigation: the sidebar's sections as
// headings, their features as groups and the feature page's tabs as
// subheadings, all in the same order (PM 420271 post 426). Legacy settings sit
// in one final Legacy group, under the features they belong to.

export const LEGACY_GROUP = "legacy";

// Settings without a feature come after the features, Legacy last.
const NO_HOME_ORDER = Number.MAX_SAFE_INTEGER - 1;
const LEGACY_ORDER = Number.MAX_SAFE_INTEGER;

// The sidebar's sections with their features. Ones it doesn't list still have
// settings: a section's hidden features (Updates) come last in it, a plugin's
// own section after the rest.
function settingSections() {
  const sections = adminIaSections({ everyTab: true });
  const pages = adminIaOutline(sections).flatMap((heading) => heading.pages);
  const listed = new Set(pages.map((page) => page.id));
  const hidden = adminIaHiddenItems();
  const pageOf = (section) => {
    const id = adminIaGroupOf(section.id)?.id;
    return listed.has(id) ? id : undefined;
  };
  return [
    ...pages.map(({ id, items }) => ({
      name: sections.find((section) => section.id === id).name,
      items: [
        ...items,
        ...sections
          .filter((section) => pageOf(section) === id)
          .flatMap((section) => section.items)
          .filter((item) => hidden.includes(item.id)),
      ],
    })),
    ...sections.filter((section) => !pageOf(section)),
  ];
}

// Settings keep their place while their tab is left out (their plugin is off),
// without a `url` to it.
export function settingHomes() {
  const homes = new Map();
  const shownTabs = new Set(
    adminIaSections()
      .flatMap((section) => section.items)
      .flatMap((item) => (item.tabs ?? []).map((tab) => `${item.id}/${tab.id}`))
  );
  for (const section of settingSections()) {
    for (const item of section.items) {
      const tabs = item.tabs ?? [];
      tabs.forEach((tab, tabIndex) => {
        const levels = tabSettings(item, tab);
        const label = [item.name, tabs.length > 1 ? tab.name : null]
          .filter(Boolean)
          .join(" › ");
        const key = `${item.id}/${tab.id}`;
        for (const [level, names] of Object.entries(levels)) {
          const legacy = level === "legacy";
          for (const name of names) {
            homes.set(name, {
              key,
              level,
              label,
              url: shownTabs.has(key) ? `/admin/features/${key}` : null,
              section: section.name,
              order: homes.size,
              feature: item.id,
              featureLabel: item.name,
              // In the Legacy group, the feature is the subheading.
              subheading: legacy ? item.id : tab.id,
              subheadingLabel: legacy ? item.name : tab.name,
              subheadingOrder: legacy ? homes.size : tabIndex,
              // A feature page with tabs shows them as subheadings.
              showSubheading: legacy || tabs.length > 1,
            });
          }
        }
      });
    }
  }
  return homes;
}

// A tab's settings (all levels), title and place, from an `item/tab` key;
// an `item` key is the whole feature (from its Advanced tab).
export function tabFilter(key) {
  const [itemId, tabId] = (key ?? "").split("/");
  const sections = adminIaSections();
  const { section, item } = findFeatureIn(sections, itemId) ?? {};
  // Named by the sidebar's section: Appearance for Branding
  const pageId = section && adminIaGroupOf(section.id)?.id;
  const pageName = (sections.find((s) => s.id === pageId) ?? section)?.name;
  if (item && tabId === undefined && item.tabs?.length) {
    const name = featurePath(pageName, item);
    const names = new Set(
      item.tabs.flatMap((t) => Object.values(tabSettings(item, t)).flat())
    );
    const url = featureUrl(item);
    // "Back" returns to the feature's first tab.
    const tab = item.tabs[0];
    return { name, names, section, item, tab, url };
  }
  const tab = item?.tabs?.find((t) => t.id === tabId);
  if (tab) {
    const name = [pageName, item.name, tab.name].join(" › ");
    const names = new Set(Object.values(tabSettings(item, tab)).flat());
    const url = `/admin/features/${item.id}/${tab.id}`;
    return { name, names, section, item, tab, url };
  }
}

// Groups settings by their feature, in IA order, then homeless ones, then
// Legacy. `names` limits the result to those settings (e.g. one tab's).
export function groupAllSettings(settings, { names = null } = {}) {
  const groups = new Map();
  const homes = settingHomes();

  for (const setting of settings) {
    if (names && !names.has(setting.setting)) {
      continue;
    }
    const home = homes.get(setting.setting) ?? NO_HOME();
    const group =
      home.level === "legacy"
        ? {
            nameKey: LEGACY_GROUP,
            name: i18n("admin.new_navigation.all_settings.legacy"),
            section: null,
            order: LEGACY_ORDER,
          }
        : {
            nameKey: home.feature,
            name: home.featureLabel,
            section: home.section,
            order: home.order,
          };
    if (!groups.has(group.nameKey)) {
      groups.set(group.nameKey, { ...group, siteSettings: [] });
    }
    groups.get(group.nameKey).siteSettings.push(setting);
  }

  return [...groups.values()].sort((a, b) => a.order - b.order);
}

// A group's settings under its subheadings: the feature page's tabs in
// order, or in the Legacy group the features. Settings keep their order
// (e.g. match strength) within a subheading.
export function settingSubheadings(siteSettings, homes = settingHomes()) {
  const subheadings = new Map();
  for (const setting of siteSettings) {
    const home = homes.get(setting.setting) ?? NO_HOME();
    if (!subheadings.has(home.subheading)) {
      subheadings.set(home.subheading, {
        key: home.subheading,
        name: home.showSubheading ? home.subheadingLabel : null,
        order: home.subheadingOrder,
        siteSettings: [],
      });
    }
    subheadings.get(home.subheading).siteSettings.push(setting);
  }
  return [...subheadings.values()].sort((a, b) => a.order - b.order);
}

const NO_HOME = () => ({
  key: "no-other-home",
  level: "advanced",
  label: i18n("admin.new_navigation.all_settings.no_other_home"),
  section: null,
  order: NO_HOME_ORDER,
  feature: "no-other-home",
  featureLabel: i18n("admin.new_navigation.all_settings.no_other_home"),
  subheading: "no-other-home",
  subheadingOrder: 0,
  showSubheading: false,
});
