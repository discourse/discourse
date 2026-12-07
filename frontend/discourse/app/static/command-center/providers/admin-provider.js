import { ajax } from "discourse/lib/ajax";
import getURL from "discourse/lib/get-url";
import { ADMIN_NAV_MAP } from "discourse/lib/sidebar/admin-nav-map";
import { scoreCommandItem } from "discourse/static/command-center/fuzzy-match";
import { i18n } from "discourse-i18n";

const TYPE_SUBTITLE_KEYS = {
  page: "command_center.subtitles.admin_page",
  setting: "command_center.subtitles.admin_setting",
  theme: "command_center.subtitles.admin_theme",
  component: "command_center.subtitles.admin_component",
  report: "command_center.subtitles.admin_report",
  upcoming_change: "command_center.subtitles.admin_upcoming_change",
};

let cachedAdminData = null;
let cachedAdminUserId = null;
let pendingAdminRequest = null;

export function resetAdminProviderCache() {
  cachedAdminData = null;
  cachedAdminUserId = null;
  pendingAdminRequest = null;
}

function mapAdminSearchResult(result, index) {
  const isReport = result.type === "report";
  const subtitleKey = TYPE_SUBTITLE_KEYS[result.type];
  const reportSlug = isReport ? result.url?.split("/").pop() : null;

  return {
    id: isReport
      ? `admin:report:${reportSlug || index}`
      : `admin:${result.type}:${result.url || index}`,
    label: result.label,
    subtitle: isReport
      ? result.description || i18n("command_center.subtitles.admin_report")
      : subtitleKey
        ? i18n(subtitleKey)
        : i18n("command_center.groups.admin"),
    icon: isReport ? "chart-bar" : result.icon || "gear",
    url: result.url,
    group: isReport ? "reports" : "admin",
    modes: ["default", "admin"],
    keywords: [result.keywords, result.description].filter(Boolean),
  };
}

function mapReportItem(report) {
  return {
    id: `admin:report:${report.type}`,
    label: report.title,
    subtitle:
      report.description || i18n("command_center.subtitles.admin_report"),
    icon: "chart-bar",
    url: getURL(`/admin/reports/${encodeURIComponent(report.type)}`),
    group: "reports",
    modes: ["default", "admin"],
    keywords: [
      report.title,
      report.type,
      report.description,
      "report",
      "reports",
    ].filter(Boolean),
  };
}

function mapFetchedAdminItems(data) {
  const items = [];

  for (const setting of data?.settings || []) {
    items.push({
      id: `admin:setting:${setting.setting}`,
      label: setting.humanized_name || setting.setting,
      subtitle: i18n("command_center.subtitles.admin_setting"),
      icon: "gear",
      url: getURL(
        `/admin/site_settings/category/all_results?filter=${encodeURIComponent(setting.setting)}`
      ),
      group: "admin",
      modes: ["default", "admin"],
      keywords: [
        setting.setting,
        setting.humanized_name,
        setting.description,
        ...(setting.keywords || []),
      ].filter(Boolean),
    });
  }

  for (const themeOrComponent of data?.themes_and_components || []) {
    const isComponent = Boolean(themeOrComponent.component);
    items.push({
      id: `admin:${isComponent ? "component" : "theme"}:${themeOrComponent.id}`,
      label: themeOrComponent.name,
      subtitle: i18n(
        isComponent
          ? "command_center.subtitles.admin_component"
          : "command_center.subtitles.admin_theme"
      ),
      icon: isComponent ? "puzzle-piece" : "paintbrush",
      url: getURL(
        `/admin/customize/${isComponent ? "components" : "themes"}/${themeOrComponent.id}`
      ),
      group: "admin",
      modes: ["default", "admin"],
      keywords: [
        themeOrComponent.name,
        themeOrComponent.description,
        isComponent ? "component" : "theme",
      ].filter(Boolean),
    });
  }

  for (const upcomingChange of data?.upcoming_changes || []) {
    items.push({
      id: `admin:upcoming_change:${upcomingChange.setting}`,
      label: upcomingChange.humanized_name || upcomingChange.setting,
      subtitle: i18n("command_center.subtitles.admin_upcoming_change"),
      icon: "flask",
      url: getURL(
        `/admin/config/upcoming-changes?changeNamesFilter=${encodeURIComponent(upcomingChange.setting)}`
      ),
      group: "admin",
      modes: ["default", "admin"],
      keywords: [
        upcomingChange.humanized_name,
        upcomingChange.setting,
        upcomingChange.description,
      ].filter(Boolean),
    });
  }

  return items;
}

function fallbackNavMapItems(context) {
  const { currentUser, router } = context;
  const items = [];

  const addLink = (link, sectionLabel) => {
    if (!currentUser?.admin && !(currentUser?.moderator && link.moderator)) {
      return;
    }

    let url = null;
    if (link.route) {
      try {
        url = link.routeModels
          ? router.urlFor(link.route, ...link.routeModels)
          : router.urlFor(link.route);
      } catch {
        url = null;
      }
    } else if (link.href) {
      url = getURL(link.href);
    }

    if (!url) {
      return;
    }

    const label = link.text || (link.label ? i18n(link.label) : null);
    if (!label) {
      return;
    }

    items.push({
      id: `admin-nav:${link.name || url}`,
      label: sectionLabel ? `${sectionLabel} › ${label}` : label,
      subtitle: i18n("command_center.subtitles.admin_page"),
      icon: link.icon || "wrench",
      url,
      group: "admin",
      modes: ["default", "admin"],
      keywords: [label, sectionLabel, url].filter(Boolean),
    });
  };

  for (const section of ADMIN_NAV_MAP) {
    const sectionLabel =
      section.text || (section.label ? i18n(section.label) : null);
    for (const link of section.links || []) {
      addLink(link, sectionLabel);
      for (const subLink of link.links || []) {
        addLink(subLink, sectionLabel);
      }
    }
  }

  return items;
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

export const adminProvider = {
  id: "core-admin",
  modes: ["default", "admin"],
  priority: 30,

  async getItems(query, context, signal) {
    const currentUser = context.currentUser;
    if (!currentUser?.staff) {
      return [];
    }

    const isAdmin = Boolean(currentUser.admin);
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

    const navItems = fallbackNavMapItems(context);
    if (!isAdmin) {
      return filterAndRank(navItems, cleanTerm, inAdminScope ? 20 : 8);
    }

    const adminSearchDataSource = context.owner.lookup(
      "service:admin-search-data-source"
    );

    if (adminSearchDataSource?._mapCached) {
      if (!cleanTerm) {
        const pages = adminSearchDataSource.pageDataSourceItems
          .slice(0, 15)
          .map(mapAdminSearchResult);
        const reports = adminSearchDataSource.reportDataSourceItems
          .slice(0, 10)
          .map(mapAdminSearchResult);
        return [...pages, ...reports];
      }

      const cachedItems = [
        ...adminSearchDataSource.pageDataSourceItems,
        ...adminSearchDataSource.settingDataSourceItems,
        ...adminSearchDataSource.themeDataSourceItems,
        ...adminSearchDataSource.componentDataSourceItems,
        ...adminSearchDataSource.reportDataSourceItems,
        ...adminSearchDataSource.upcomingChangeDataSourceItems,
      ].map(mapAdminSearchResult);

      const reportItems = cachedItems.filter(
        (item) => item.group === "reports"
      );
      const otherItems = cachedItems.filter((item) => item.group !== "reports");

      return [
        ...filterAndRank(reportItems, cleanTerm, 8),
        ...filterAndRank(otherItems, cleanTerm, inAdminScope ? 18 : 8),
      ];
    }

    const data = await loadAdminSearchData(currentUser.id);
    if (signal?.aborted) {
      return [];
    }

    const reportItems = (data?.reports || []).map(mapReportItem);
    const otherItems = [...navItems, ...mapFetchedAdminItems(data)];

    if (!cleanTerm) {
      return [...navItems.slice(0, 15), ...reportItems.slice(0, 10)];
    }

    return [
      ...filterAndRank(reportItems, cleanTerm, 8),
      ...filterAndRank(otherItems, cleanTerm, inAdminScope ? 18 : 8),
    ];
  },
};
