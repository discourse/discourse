import { waitForPromise } from "@ember/test-waiters";
import { loadAdminFeatureData } from "discourse/lib/admin-ia-plugin-features";
import { ajax } from "discourse/lib/ajax";
import { scoreCommandItem } from "discourse/static/command-center/fuzzy-match";
import {
  formatAdminReportItem,
  formatAdminSettingItem,
  formatAdminThemeOrComponentItem,
  formatAdminUpcomingChangeItem,
} from "discourse/static/command-center/providers/admin-nav-index";

let pendingAdminRequest = null;
let pendingAdminUserId = null;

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

function featureIndex(context) {
  return context?.sessionCache?.get("adminFeatureIndex");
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
    settings: (data?.settings || []).map((setting) =>
      formatAdminSettingItem(setting, { settingTitles: index?.settingTitles })
    ),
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

// Admin pages are the features, in the navigation's words. The registry is admin-only, so it's
// loaded on demand rather than bundled here.
export function preloadAdminFeatureIndex(context) {
  if (!context?.currentUser?.staff || featureIndex(context)) {
    return Promise.resolve(null);
  }

  return waitForPromise(
    Promise.all([
      import("discourse/admin/lib/admin-ia-actions"),
      loadAdminFeatureData(),
    ])
      .then(([{ featureSearchIndex }]) => {
        const index = featureSearchIndex(context.currentUser, context.router);
        context.sessionCache?.set("adminFeatureIndex", index);
        return index;
      })
      .catch(() => null)
  );
}

export const adminNavProvider = {
  id: "core-admin-nav",
  modes: ["default", "admin"],
  priority: 25,

  getItems(query, context) {
    if (!context?.currentUser?.staff) {
      return [];
    }

    const pages = featureIndex(context)?.pages ?? [];
    const term = query
      ?.trim()
      .replace(/^[#@>]\s*/, "")
      .toLowerCase();
    const isTerm = (name) => name?.toLowerCase() === term;
    // In the admin, a page's exact name finds it first. A part's heading finds
    // its page before the features under it.
    const inAdmin = context.isAdmin || context.scope === "admin";
    return pages.map((page) =>
      page.headings?.some(isTerm) || (inAdmin && isTerm(page.name))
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

// "Turn on/off …" and "Search all settings for …". The feature registry is admin-only, so it's
// loaded on demand rather than bundled here.
export const adminFeatureActionsProvider = {
  id: "core-admin-feature-actions",
  modes: ["default", "admin", "commands"],
  priority: 20,

  async getItems(query, context) {
    const term = query?.trim().replace(/^>\s*/, "") || "";
    if (!context?.currentUser?.admin || term.length < 2) {
      return [];
    }

    return waitForPromise(
      Promise.all([
        import("discourse/admin/lib/admin-ia-actions"),
        loadAdminFeatureData(),
      ]).then(async ([{ actionItems }]) => {
        const toggles = context.owner.lookup("service:admin-feature-toggles");
        await toggles.load();
        return actionItems(term, toggles);
      })
    );
  },
};
