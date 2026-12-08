import { ajax } from "discourse/lib/ajax";
import { scoreCommandItem } from "discourse/static/command-center/fuzzy-match";
import {
  buildAdminNavIndex,
  formatAdminReportItem,
  formatAdminSettingItem,
  formatAdminThemeOrComponentItem,
  formatAdminUpcomingChangeItem,
} from "discourse/static/command-center/providers/admin-nav-index";

let cachedAdminData = null;
let cachedAdminUserId = null;
let pendingAdminRequest = null;

export function resetAdminProviderCache() {
  cachedAdminData = null;
  cachedAdminUserId = null;
  pendingAdminRequest = null;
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

async function loadAdminSearchData(userId) {
  if (cachedAdminUserId !== userId) {
    cachedAdminData = null;
    cachedAdminUserId = userId;
    pendingAdminRequest = null;
  }

  if (cachedAdminData) {
    return cachedAdminData;
  }

  if (pendingAdminRequest) {
    return pendingAdminRequest;
  }

  const request = ajax("/admin/search/all.json")
    .then((data) => {
      if (cachedAdminUserId === userId) {
        cachedAdminData = data;
      }
      return data;
    })
    .catch(() => null)
    .finally(() => {
      if (pendingAdminRequest === request) {
        pendingAdminRequest = null;
      }
    });

  pendingAdminRequest = request;
  return request;
}

function getAsyncCatalog(data, context) {
  const cached = context?.sessionCache?.get("adminAsyncCatalog");
  if (cached?.data === data) {
    return cached;
  }

  const { settingPageMap, pluginsMap } = buildAdminNavIndex(context);
  const catalog = {
    data,
    reports: (data?.reports || []).map(formatAdminReportItem),
    themesAndComponents: (data?.themes_and_components || []).map(
      formatAdminThemeOrComponentItem
    ),
    upcomingChanges: (data?.upcoming_changes || []).map(
      formatAdminUpcomingChangeItem
    ),
    settings: (data?.settings || []).map((setting) =>
      formatAdminSettingItem(setting, {
        router: context.router,
        pluginsMap,
        settingPageMap,
      })
    ),
  };

  context?.sessionCache?.set("adminAsyncCatalog", catalog);
  return catalog;
}

export const adminNavProvider = {
  id: "core-admin-nav",
  modes: ["default", "admin"],
  priority: 25,

  getItems(_query, context) {
    if (!context?.currentUser?.staff) {
      return [];
    }

    return buildAdminNavIndex(context).pages;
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
    const prioritizeAdmin = inAdminScope || Boolean(context.isAdmin);

    if (
      !inAdminScope &&
      (trimmed.startsWith("@") ||
        trimmed.startsWith("#") ||
        cleanTerm.length < 2)
    ) {
      return [];
    }

    const data = await loadAdminSearchData(currentUser.id);
    if (signal?.aborted || !data) {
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
  },
};
