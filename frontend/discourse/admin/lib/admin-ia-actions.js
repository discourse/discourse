import { settingHomes } from "discourse/admin/lib/admin-ia-all-settings";
import {
  featureUrl,
  opensElsewhere,
} from "discourse/admin/lib/admin-ia-destination";
import {
  adminIaSections,
  featurePath,
  findAdminIaPage,
  visibleAdminIaSections,
} from "discourse/admin/lib/admin-ia-registry";
import { adminIaGroupOf } from "discourse/lib/admin-ia-groups";
import {
  adminIaNavSidebar,
  toggleSettingFor,
} from "discourse/lib/admin-ia-sections";
import getURL from "discourse/lib/get-url";
import { i18n } from "discourse-i18n";

const VERB = /^(turn on|turn off|enable|disable)\s+/;

// Not cached: plugins can add features after the first call.
function toggleableFeatures() {
  return adminIaSections()
    .flatMap((section) =>
      section.items
        .filter((item) => !item.shortcut)
        .flatMap((item) => [
          { name: item.name, setting: toggleSettingFor(item.id) },
          ...(item.tabs ?? []).map((tab) => ({
            name: `${item.name} › ${tab.name}`,
            setting: toggleSettingFor(item.id, tab.id),
          })),
        ])
    )
    .filter((feature) => feature.setting);
}

// Spike: admin actions for the command center. "chat" offers to turn Chat on or
// off (whichever it isn't); "turn off chat" only offers that. `isOn(setting)`
// is undefined for settings the site doesn't have.
export function homeActions(filter, isOn, limit = 3) {
  const query = filter.trim().toLowerCase();
  if (!query) {
    return [];
  }

  const verb = query.match(VERB)?.[1];
  const want = verb ? ["turn on", "enable"].includes(verb) : undefined;
  const term = query.replace(VERB, "");

  const toggles = toggleableFeatures()
    .filter(
      (feature) =>
        isOn(feature.setting) !== undefined &&
        feature.name.toLowerCase().includes(term)
    )
    .map((feature) => ({ ...feature, on: !isOn(feature.setting) }))
    .filter((action) => want === undefined || action.on === want)
    .slice(0, limit);

  return [
    ...toggles.map(({ name, setting, on }) => ({
      type: "toggle",
      name,
      setting,
      on,
    })),
    { type: "search", term: filter.trim() },
  ];
}

// Command center items for `homeActions`, given the admin-feature-toggles
// service: toggles switch in place, the search opens All settings.
export function actionItems(filter, toggles) {
  const isOn = (setting) =>
    toggles.has(setting) ? toggles.isOn(setting) : undefined;
  const isOffer = !VERB.test(filter.trim().toLowerCase());

  return homeActions(filter, isOn).map((action) =>
    action.type === "toggle"
      ? {
          id: `admin-feature-toggle:${action.setting}`,
          label: i18n(
            `admin.new_navigation.actions.${action.on ? "turn_on" : "turn_off"}`,
            { name: action.name }
          ),
          icon: action.on ? "toggle-on" : "toggle-off",
          group: "admin",
          modes: ["default", "admin", "commands"],
          isOffer,
          perform: () => toggles.toggle(action.setting, action.name),
        }
      : {
          id: `admin-all-settings:${action.term}`,
          label: i18n("admin.new_navigation.actions.search_all_settings", {
            term: action.term,
          }),
          icon: "gear",
          group: "search",
          modes: ["default", "admin"],
          url: getURL(
            `/admin/all-settings?filter=${encodeURIComponent(action.term)}`
          ),
        }
  );
}

function featurePage(
  id,
  { label, name, description, icon, url, keywords, primary, headings }
) {
  return {
    id: `admin:feature:${id}`,
    label,
    subtitle: description || i18n("command_center.subtitles.admin_page"),
    icon,
    url,
    group: "admin",
    modes: ["default", "admin"],
    primaryNav: primary,
    name,
    headings,
    keywords: [...keywords, "admin"].filter(Boolean),
  };
}

function pageUrl(tab, router) {
  try {
    if (tab.href) {
      return getURL(tab.href);
    }
    return tab.route
      ? router.urlFor(tab.route, ...(tab.routeModels ?? []))
      : null;
  } catch {
    return null;
  }
}

// The admin pages outside the features: Recent activity (its Recent views
// and, for admins, Recent changes tabs) and Explore; All features and All
// settings for admins.
function otherPages(user) {
  const t = (key) => i18n(`admin.new_navigation.${key}`);
  const activity = t("recent_activity.title");
  const pages = [
    [
      "history",
      activity,
      "/admin/history",
      "clock-rotate-left",
      [t("recent_activity.views"), t("history.title")],
    ],
    ["explore", t("explore_page.title"), "/admin/explore", "lightbulb", []],
  ];
  if (user?.admin) {
    pages.push(
      [
        "recent_changes",
        `${activity} › ${t("recent_activity.changes")}`,
        "/admin/recent-changes",
        "list-check",
        [activity, t("recent_activity.changes")],
      ],
      ["features", t("features.title"), "/admin/features", "table-cells", []],
      [
        "all_settings",
        t("all_settings.title"),
        "/admin/all-settings",
        "sliders",
        [],
      ]
    );
  }
  return pages.map(([id, label, path, icon, keywords]) =>
    featurePage(id, {
      label,
      icon,
      url: getURL(path),
      keywords: [label, ...keywords],
      primary: true,
    })
  );
}

// The words a tab's `keywords` translations list (`|`-separated), like
// "smtp" for Email › Server.
function tabKeywords(tab) {
  return (tab.keywords ?? []).flatMap((key) =>
    i18n(key).toLowerCase().split("|")
  );
}

// The pages of cards the admin sidebar links to (Appearance, Member
// experience…), as admins see them.
function sidebarPages(user) {
  if (!user?.admin) {
    return [];
  }
  return adminIaNavSidebar()
    .flatMap((heading) => heading.links)
    .filter((link) => link.group)
    .map((link) => findAdminIaPage(link.group, user))
    .filter((page) => page?.items?.length);
}

// The command center's admin pages; `settingTitles` names each setting's home.
// A feature is named by the sidebar's page it is on (Member experience ›
// Search), so a result reads like the link it lights up.
export function featureSearchIndex(user, router) {
  const sidebar = sidebarPages(user);
  const pageName = (section) =>
    sidebar.find((page) => page.id === adminIaGroupOf(section.id)?.id)?.name ??
    section.name;

  const pages = sidebar.map((page) => {
    const headings = (page.parts ?? []).map((part) => part.title);
    return featurePage(`page/${page.id}`, {
      label: page.name,
      name: page.name,
      description: page.description,
      icon: page.icon,
      url: getURL(`/admin/features/${page.id}`),
      keywords: [...headings, page.name, page.id],
      headings,
      primary: true,
    });
  });

  for (const section of visibleAdminIaSections(user)) {
    for (const item of section.items.filter((i) => !i.shortcut)) {
      const label = featurePath(pageName(section), item);
      const tabNames = item.tabs.map((tab) => tab.name);
      pages.push(
        featurePage(`${section.id}/${item.id}`, {
          label,
          name: item.name,
          description: item.description,
          icon: item.icon,
          url: getURL(featureUrl(item)),
          keywords: [
            pageName(section),
            section.name,
            item.name,
            item.id,
            ...tabNames,
            ...item.tabs.flatMap(tabKeywords),
          ],
          primary: true,
        })
      );

      for (const tab of item.tabs) {
        if (item.tabs.length > 1) {
          pages.push(
            featurePage(`${section.id}/${item.id}/${tab.id}`, {
              label: `${label} › ${tab.name}`,
              description: tab.description ?? item.description,
              icon: item.icon,
              url: opensElsewhere(item, tab)
                ? pageUrl(tab, router)
                : getURL(`/admin/features/${item.id}/${tab.id}`),
              keywords: [
                pageName(section),
                section.name,
                item.name,
                tab.name,
                ...tabKeywords(tab),
              ],
            })
          );
        }
      }
    }
  }

  const settingTitles = new Map(
    [...settingHomes()].map(([name, home]) => [name, home.title])
  );
  return { pages: [...pages, ...otherPages(user)], settingTitles };
}
