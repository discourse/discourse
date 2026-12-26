import { waitForPromise } from "@ember/test-waiters";
import { ajax } from "discourse/lib/ajax";
import { withoutPrefix } from "discourse/lib/get-url";
import loadAdminModule from "discourse/lib/load-admin-module";
import { getAdditionalAdminSidebarSectionLinks } from "discourse/lib/sidebar/admin-sidebar";
import { scoreCommandItem } from "discourse/static/command-center/fuzzy-match";
import {
  buildAdminNavIndex,
  formatAdminAllSettingsItem,
  formatAdminLinkPages,
  formatAdminReportItem,
  formatAdminSettingItem,
  formatAdminThemeOrComponentItem,
  formatAdminUpcomingChangeItem,
} from "discourse/static/command-center/providers/admin-nav-index";
import { i18n } from "discourse-i18n";

let pendingAdminRequest = null;
let pendingAdminUserId = null;
// The new navigation's sidebar sections and old URL redirects, loaded with the
// feature index.
let adminNewNavigation = null;
let adminPageRedirects = null;

// The new navigation lives in the admin bundle, so it's loaded on demand.
function loadAdminFeatureData() {
  return loadAdminModule("lib/admin-ia-plugin-features").then((features) =>
    features.loadAdminFeatureData()
  );
}

export function resetAdminProviderCache() {
  pendingAdminRequest = null;
  pendingAdminUserId = null;
}

function filterAndRank(items, query, limit) {
  if (!query) {
    return items.slice(0, limit);
  }

  const matched = [];
  for (const item of items) {
    const match = scoreCommandItem(item, query);
    if (match) {
      matched.push({ item, score: match.score });
    }
  }

  matched.sort((a, b) => b.score - a.score);
  return matched.slice(0, limit).map((entry) => entry.item);
}

async function loadAdminSearchData(userId, sessionCache) {
  if (sessionCache?.has("adminSearchData")) {
    return sessionCache.get("adminSearchData");
  }

  let request;
  if (pendingAdminRequest && pendingAdminUserId === userId) {
    request = pendingAdminRequest;
  } else {
    pendingAdminUserId = userId;
    request = ajax("/admin/search/all.json")
      .catch(() => null)
      .finally(() => {
        if (pendingAdminRequest === request) {
          pendingAdminRequest = null;
          pendingAdminUserId = null;
        }
      });
    pendingAdminRequest = request;
  }

  const data = await request;
  if (data) {
    sessionCache?.set("adminSearchData", data);
  }
  return data;
}

function newNavigation(context) {
  return Boolean(
    context?.siteSettings?.admin_new_navigation && context.currentUser?.staff
  );
}

function featureIndex(context) {
  return context?.sessionCache?.get("adminFeatureIndex");
}

export function hasAdminFeatureIndex(context) {
  return Boolean(featureIndex(context));
}

function formatSettings(settings, context) {
  if (newNavigation(context)) {
    const settingTitles = featureIndex(context)?.settingTitles;
    return settings.map((setting) =>
      formatAdminAllSettingsItem(setting, settingTitles)
    );
  }

  const { settingPageMap, pluginsMap } = buildAdminNavIndex(context);
  return settings.map((setting) =>
    formatAdminSettingItem(setting, {
      router: context.router,
      pluginsMap,
      settingPageMap,
    })
  );
}

function getAsyncCatalog(data, context) {
  const index = featureIndex(context);
  const cached = context?.sessionCache?.get("adminAsyncCatalog");
  if (cached?.data === data && cached.index === index) {
    return cached;
  }

  const catalog = {
    data,
    index,
    reports: (data?.reports || []).map(formatAdminReportItem),
    themesAndComponents: (data?.themes_and_components || []).map(
      formatAdminThemeOrComponentItem
    ),
    upcomingChanges: (data?.upcoming_changes || []).map(
      formatAdminUpcomingChangeItem
    ),
    settings: formatSettings(data?.settings || [], context),
  };

  context?.sessionCache?.set("adminAsyncCatalog", catalog);
  return catalog;
}

function queryAdminCatalog(data, query, context) {
  if (!context?.currentUser?.admin || !data) {
    return [];
  }

  const trimmed = query?.trim() || "";
  const cleanTerm = trimmed.replace(/^[#@>]\s*/, "");
  const inAdminScope = context.scope === "admin";
  const prioritizeAdmin = inAdminScope || Boolean(context.isAdmin);

  if (
    !inAdminScope &&
    (trimmed.startsWith("@") || trimmed.startsWith("#") || cleanTerm.length < 2)
  ) {
    return [];
  }

  const catalog = getAsyncCatalog(data, context);

  if (!cleanTerm) {
    return catalog.reports.slice(0, 10);
  }

  return [
    ...filterAndRank(catalog.reports, cleanTerm, prioritizeAdmin ? 12 : 6),
    ...filterAndRank(
      catalog.themesAndComponents,
      cleanTerm,
      prioritizeAdmin ? 8 : 4
    ),
    ...filterAndRank(
      catalog.upcomingChanges,
      cleanTerm,
      prioritizeAdmin ? 8 : 4
    ),
    ...filterAndRank(catalog.settings, cleanTerm, prioritizeAdmin ? 15 : 5),
  ];
}

export function preloadAdminSearchData(context) {
  if (!context?.currentUser?.admin) {
    return Promise.resolve(null);
  }

  return loadAdminSearchData(context.currentUser.id, context.sessionCache);
}

export const cachedAdminCatalogProvider = {
  id: "core-admin-cached",
  modes: ["default", "admin"],
  priority: 30,

  getItems(query, context) {
    if (
      !context?.currentUser?.admin ||
      !context?.sessionCache?.has("adminSearchData")
    ) {
      return [];
    }

    return queryAdminCatalog(
      context.sessionCache.get("adminSearchData"),
      query,
      context
    );
  },
};

// New admin navigation: the features and their tabs, in the navigation's words.
// The registry lives in the admin bundle, so it's loaded on demand.
export function preloadAdminFeatureIndex(context) {
  if (!newNavigation(context) || featureIndex(context)) {
    return Promise.resolve(null);
  }

  return waitForPromise(
    Promise.all([
      loadAdminModule("lib/admin-ia-actions"),
      loadAdminModule("lib/sidebar/admin-new-navigation"),
      loadAdminModule("lib/admin-page-redirects"),
      loadAdminFeatureData(),
    ])
      .then(([{ featureSearchIndex }, navigation, redirects]) => {
        adminNewNavigation = navigation;
        adminPageRedirects = redirects;
        const index = featureSearchIndex(context.currentUser, context.router);
        context.sessionCache?.set("adminFeatureIndex", index);
        return index;
      })
      .catch(() => null)
  );
}

// /admin, which today's index names Dashboard, is Home.
function withHome(pages) {
  return pages.map((page) =>
    page.id === "admin:page:admin_home"
      ? {
          ...page,
          label: i18n("admin.new_navigation.home.title"),
          subtitle: i18n("command_center.subtitles.admin_page"),
        }
      : page
  );
}

// The sidebar's Other section: plugin features no section takes (admins) and
// the links plugins add to the root.
function otherPages(context) {
  const moderator = !context.currentUser.admin;
  const extraLinks = (
    getAdditionalAdminSidebarSectionLinks().root ?? []
  ).filter((link) => !moderator || link.moderator);
  const section = adminNewNavigation?.otherSection({ extraLinks, moderator });
  return section
    ? formatAdminLinkPages(section.links, context, section.text)
    : [];
}

// An old URL whose page a feature tab shows in place opens the tab, which is
// listed already. So is the review queue's, though /review itself stays: it
// isn't an admin URL.
function opensFeatureTab(page, context) {
  return Boolean(
    page.id === "admin:page:admin_review" ||
    adminPageRedirects?.adminPageRedirectTarget(
      withoutPrefix(page.url),
      context.currentUser,
      context.router
    )
  );
}

// Feature pages and Other first; today's pages stay listed (as in the sidebar)
// unless one of those already opens them or shows them in place.
function adminPages(context) {
  const todaysPages = buildAdminNavIndex(context).pages;
  if (!newNavigation(context)) {
    return todaysPages;
  }
  const index = featureIndex(context);
  if (!index) {
    return withHome(todaysPages);
  }

  const cached = context.sessionCache?.get("adminFeaturePages");
  if (cached?.index === index) {
    return cached.pages;
  }

  const listed = [...index.pages, ...otherPages(context)];
  const listedUrls = new Set(listed.map((page) => page.url));
  const pages = [
    ...listed,
    ...withHome(todaysPages).filter(
      (page) => !listedUrls.has(page.url) && !opensFeatureTab(page, context)
    ),
  ];
  context.sessionCache?.set("adminFeaturePages", { index, pages });
  return pages;
}

export const adminNavProvider = {
  id: "core-admin-nav",
  modes: ["default", "admin"],
  priority: 25,

  getItems(query, context) {
    if (!context?.currentUser?.staff) {
      return [];
    }

    const pages = adminPages(context);
    if (!context.isAdmin && context.scope !== "admin") {
      return pages;
    }

    // In the admin, a feature's exact name finds it first
    const term = query
      ?.trim()
      .replace(/^[#@>]\s*/, "")
      .toLowerCase();
    return pages.map((page) =>
      term && page.name?.toLowerCase() === term
        ? { ...page, prioritized: true }
        : page
    );
  },
};

export const adminProvider = {
  id: "core-admin",
  modes: ["default", "admin"],
  priority: 30,

  async getItems(query, context, signal) {
    const currentUser = context?.currentUser;
    if (!currentUser?.admin) {
      return [];
    }

    const trimmed = query?.trim() || "";
    const cleanTerm = trimmed.replace(/^[#@>]\s*/, "");
    const inAdminScope = context.scope === "admin";

    if (
      !inAdminScope &&
      (trimmed.startsWith("@") ||
        trimmed.startsWith("#") ||
        cleanTerm.length < 2)
    ) {
      return [];
    }

    const data = context.sessionCache?.has("adminSearchData")
      ? context.sessionCache.get("adminSearchData")
      : await loadAdminSearchData(currentUser.id, context.sessionCache);
    if (signal?.aborted || !data) {
      return [];
    }

    return queryAdminCatalog(data, query, context);
  },
};

// New admin navigation: "Turn on/off …" and "Search all settings for …".
export const adminFeatureActionsProvider = {
  id: "core-admin-feature-actions",
  modes: ["default", "admin", "commands"],
  priority: 20,

  async getItems(query, context) {
    const term = query?.trim().replace(/^>\s*/, "") || "";
    if (
      !newNavigation(context) ||
      !context.currentUser.admin ||
      term.length < 2
    ) {
      return [];
    }

    return waitForPromise(
      Promise.all([
        loadAdminModule("lib/admin-ia-actions"),
        loadAdminFeatureData(),
      ]).then(async ([{ actionItems }]) => {
        const toggles = context.owner.lookup("service:admin-feature-toggles");
        await toggles.load();
        return actionItems(term, toggles);
      })
    );
  },
};
