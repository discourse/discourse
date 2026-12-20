import getURL from "discourse/lib/get-url";
import I18n, { i18n } from "discourse-i18n";

function lookupTranslation(key) {
  const value = I18n.findTranslationWithFallback(key, {});
  return typeof value === "string" ? value : null;
}

export function stripHtml(text) {
  if (!text) {
    return "";
  }

  return String(text)
    .replace(/<\/?(?:p|div|li|br|hr|h[1-6]|tr|th|td|blockquote)\b[^>]*>/gi, " ")
    .replace(/<[^>]*>/g, "")
    .replace(/\s+/g, " ")
    .trim();
}

function appendQueryParam(baseUrl, paramName, value) {
  const separator = baseUrl.includes("?") ? "&" : "?";
  return `${baseUrl}${separator}${paramName}=${encodeURIComponent(value)}`;
}

export function formatAdminReportItem(report) {
  const description = stripHtml(report.description);

  return {
    id: `admin:report:${report.type}`,
    label: report.title,
    subtitle: description || i18n("command_center.subtitles.admin_report"),
    icon: "chart-bar",
    url: getURL(
      `/admin/features/analytics/reports/reports/${encodeURIComponent(report.type)}`
    ),
    group: "reports",
    modes: ["default", "admin"],
    keywords: [
      report.title,
      report.type,
      report.type?.replaceAll("_", " "),
      description,
      "report",
      "reports",
    ].filter(Boolean),
  };
}

// A setting is named by its home in the admin navigation (or its plugin or
// category when it has none) and opens in All settings.
export function formatAdminSettingItem(setting, { settingTitles } = {}) {
  const home =
    settingTitles?.get(setting.setting) ||
    (setting.plugin
      ? i18n("admin.plugins.title")
      : setting.category &&
        lookupTranslation(
          `admin.site_settings.categories.${setting.category}`
        ));
  const settingName = setting.humanized_name || setting.setting;
  const description = stripHtml(setting.description);

  return {
    id: `admin:setting:${setting.setting}`,
    label: home ? `${home} › ${settingName}` : settingName,
    subtitle: description || i18n("command_center.subtitles.admin_setting"),
    icon: "gear",
    url: appendQueryParam(
      getURL("/admin/all-settings"),
      "filter",
      setting.setting
    ),
    group: "admin_settings",
    modes: ["default", "admin"],
    keywords: [
      setting.setting,
      setting.setting?.replaceAll("_", " "),
      setting.humanized_name,
      home,
      description,
      ...(setting.keywords || []),
      "setting",
      "site setting",
    ].filter(Boolean),
  };
}

export function formatAdminThemeOrComponentItem(themeOrComponent) {
  const isComponent = Boolean(themeOrComponent.component);
  const typeLabel = i18n(
    isComponent
      ? "command_center.subtitles.admin_component"
      : "command_center.subtitles.admin_theme"
  );
  const description = stripHtml(themeOrComponent.description);

  return {
    id: `admin:${isComponent ? "component" : "theme"}:${themeOrComponent.id}`,
    label: themeOrComponent.name,
    subtitle: description ? `${typeLabel} · ${description}` : typeLabel,
    icon: isComponent ? "puzzle-piece" : "paintbrush",
    url: getURL(
      `/admin/features/appearance/themes-and-components/themes/${themeOrComponent.id}`
    ),
    group: "admin",
    modes: ["default", "admin"],
    keywords: [
      themeOrComponent.name,
      description,
      isComponent ? "theme component" : "theme",
      isComponent ? "component" : null,
    ].filter(Boolean),
  };
}

export function formatAdminUpcomingChangeItem(upcomingChange) {
  const typeLabel = i18n("command_center.subtitles.admin_upcoming_change");
  const description = stripHtml(upcomingChange.description);

  return {
    id: `admin:upcoming_change:${upcomingChange.setting}`,
    label: upcomingChange.humanized_name || upcomingChange.setting,
    subtitle: description ? `${typeLabel} · ${description}` : typeLabel,
    icon: "flask",
    url: appendQueryParam(
      getURL("/admin/config/upcoming-changes"),
      "changeNamesFilter",
      upcomingChange.setting
    ),
    group: "admin",
    modes: ["default", "admin"],
    keywords: [
      upcomingChange.humanized_name,
      upcomingChange.setting,
      upcomingChange.setting?.replaceAll("_", " "),
      description,
      "upcoming",
      "upcoming change",
    ].filter(Boolean),
  };
}
