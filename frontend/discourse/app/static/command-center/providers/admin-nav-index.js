import { configNavForPlugin } from "discourse/lib/admin-plugin-config-nav";
import { adminRouteValid } from "discourse/lib/admin-utilities";
import getURL from "discourse/lib/get-url";
import { cloneJSON } from "discourse/lib/object";
import PreloadStore from "discourse/lib/preload-store";
import { ADMIN_NAV_MAP } from "discourse/lib/sidebar/admin-nav-map";
import { getAdditionalAdminSidebarSectionLinks } from "discourse/lib/sidebar/admin-sidebar";
import { applyValueTransformer } from "discourse/lib/transformer";
import { stripDiscoursePrefix } from "discourse/lib/utilities";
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

function resolveLabel(obj) {
  if (!obj) {
    return "";
  }

  const text = obj.label
    ? obj.text
      ? i18n(obj.label, { translatedFallback: obj.text })
      : i18n(obj.label)
    : obj.text || "";

  return stripDiscoursePrefix(text);
}

function resolveDescription(description) {
  if (!description) {
    return "";
  }

  if (!description.includes(" ") && description.includes(".")) {
    const translated = lookupTranslation(description);
    return translated ? stripHtml(translated) : "";
  }

  return stripHtml(description);
}

function resolveLinkKeywords(keywords) {
  if (!keywords) {
    return [];
  }

  if (Array.isArray(keywords)) {
    return keywords.filter(Boolean);
  }

  if (!keywords.includes(" ") && keywords.includes(".")) {
    const translated = lookupTranslation(keywords);
    if (translated) {
      return translated
        .split("|")
        .map((keyword) => keyword.trim())
        .filter(Boolean);
    }
    return [];
  }

  return String(keywords)
    .split("|")
    .map((keyword) => keyword.trim())
    .filter(Boolean);
}

function resolveLinkUrl(link, router, fallbackRouteModels = null) {
  if (link.route) {
    const options = link.query ? [{ queryParams: link.query }] : [];
    const models = Array.isArray(link.routeModels) ? link.routeModels : [];

    try {
      return router.urlFor(link.route, ...models, ...options);
    } catch {
      if (fallbackRouteModels?.length) {
        try {
          return router.urlFor(link.route, ...fallbackRouteModels, ...options);
        } catch {
          return null;
        }
      }
      return null;
    }
  }

  if (link.href) {
    return getURL(link.href);
  }

  return null;
}

function buildPluginsMap(router, safeMode) {
  if (safeMode) {
    return {};
  }

  const pluginsMap = {};
  for (const plugin of PreloadStore.get("visiblePlugins") || []) {
    if (
      plugin.admin_route &&
      plugin.enabled &&
      adminRouteValid(router, plugin.admin_route)
    ) {
      pluginsMap[plugin.name] = plugin;
    }
  }

  return pluginsMap;
}

function buildPluginAdminRouteLinks(pluginsMap) {
  const pluginLinks = Object.values(pluginsMap).map((plugin) => {
    const pluginAdminRoute = plugin.admin_route.use_new_show_route
      ? "adminPlugins.show"
      : `adminPlugins.${plugin.admin_route.location}`;
    const pluginConfigNav = configNavForPlugin(plugin.name);

    let pluginNavLinks = [];
    if (Array.isArray(pluginConfigNav?.links)) {
      pluginNavLinks = pluginConfigNav.links
        .filter((link) => link.route !== `${pluginAdminRoute}.${plugin.name}`)
        .map((link) => ({
          ...link,
          icon: link.icon || "gear",
          routeModels:
            link.routeModels || (link.route ? [plugin.name] : undefined),
          fallbackRouteModels:
            !link.routeModels &&
            link.route &&
            plugin.admin_route.location !== plugin.name
              ? [plugin.admin_route.location]
              : undefined,
        }));
    }

    return {
      name: `admin_plugin_${plugin.admin_route.location}`,
      route: pluginAdminRoute,
      routeModels: plugin.admin_route.use_new_show_route
        ? [plugin.admin_route.location]
        : [],
      label: plugin.admin_route.label,
      text: plugin.humanized_name,
      icon: applyValueTransformer("admin-plugin-icon", "gear", {
        pluginId: plugin.name,
      }),
      description: plugin.description,
      extraKeywords: [plugin.name, plugin.humanized_name].filter(Boolean),
      links: pluginNavLinks,
    };
  });

  return pluginLinks.sort(
    (a, b) =>
      resolveLabel(a).localeCompare(resolveLabel(b)) ||
      a.name.localeCompare(b.name)
  );
}

function buildFullNavMap(context, pluginsMap, safeMode) {
  const { currentUser, site, siteSettings } = context;
  const navMap = cloneJSON(ADMIN_NAV_MAP);

  const appendToSection = (sectionName, links) => {
    if (!links?.length) {
      return;
    }
    const section = navMap.find((entry) => entry.name === sectionName);
    section?.links.push(...links);
  };

  const appendToSubSection = (linkName, links) => {
    if (!links?.length) {
      return;
    }
    const parentLink = navMap
      .flatMap((entry) => entry.links)
      .find((entry) => entry.name === linkName);
    if (parentLink) {
      parentLink.links ||= [];
      parentLink.links.push(...links);
    }
  };

  appendToSection("root", [
    {
      name: "admin_upcoming_changes",
      route: "adminConfig.upcomingChanges",
      label: "admin.config.upcoming_changes.title",
      description: "admin.config.upcoming_changes.header_description",
      icon: "flask",
      keywords: "admin.config.upcoming_changes.keywords",
    },
  ]);

  if (siteSettings?.enable_form_templates) {
    appendToSection("appearance", [
      {
        name: "admin_customize_form_templates",
        route: "adminCustomizeFormTemplates",
        label: "admin.config.form_templates.title",
        description: "admin.config.form_templates.header_description",
        icon: "list",
      },
    ]);
  }

  if (siteSettings?.enable_gifs) {
    appendToSection("appearance", [
      {
        name: "admin_gifs",
        route: "adminConfig.gifs.settings",
        label: "admin.config.gifs.title",
        description: "admin.config.gifs.header_description",
        icon: "gif",
        settings_area: "gifs",
      },
    ]);
  }

  if (!safeMode) {
    if (currentUser.admin) {
      appendToSection("plugins", buildPluginAdminRouteLinks(pluginsMap));
    }

    const pluginsSection = navMap.find((entry) => entry.name === "plugins");
    const installedPluginsLink = pluginsSection?.links.find(
      (entry) => entry.name === "admin_installed_plugins"
    );
    if (installedPluginsLink) {
      installedPluginsLink.extraKeywords = (
        PreloadStore.get("visiblePlugins") || []
      )
        .flatMap((plugin) => [plugin.name, plugin.humanized_name])
        .filter(Boolean);
    }

    if (site?.admin_config_login_routes?.length) {
      appendToSubSection(
        "admin_login",
        site.admin_config_login_routes.map((routeName) => ({
          name: `admin_login_${routeName}`,
          route: "adminConfig.login.plugin-tab",
          routeModels: [routeName],
          icon: "unlock",
          label: `admin.config.login.sub_pages.${routeName}`,
          text: routeName,
          settings_area: routeName,
        }))
      );
    }
  }

  if (site?.category_types?.length) {
    appendToSubSection(
      "admin_category_management",
      site.category_types
        .filter((categoryType) => categoryType?.id && categoryType?.name)
        .map((categoryType) => ({
          name: `admin_category_management_type_${categoryType.id}`,
          route: "adminConfig.categoryManagement.type",
          routeModels: [categoryType.id],
          text: categoryType.name,
          icon: "folder",
        }))
    );
  }

  for (const [sectionName, extraLinks] of Object.entries(
    getAdditionalAdminSidebarSectionLinks()
  )) {
    if (extraLinks?.length) {
      appendToSection(
        sectionName,
        extraLinks.map((link) => ({ ...link }))
      );
    }
  }

  if (!currentUser.admin) {
    return navMap
      .map((section) => ({
        ...section,
        links: section.links
          .filter((link) => link.moderator)
          .map((link) => {
            if (!link.links?.length) {
              return link;
            }
            return {
              ...link,
              links: link.links.filter((subLink) => {
                if (subLink.moderator === false) {
                  return false;
                }
                if (
                  subLink.name === "admin_logs_screened_emails" &&
                  currentUser.can_see_emails === false
                ) {
                  return false;
                }
                if (
                  subLink.name === "admin_logs_screened_ip_addresses" &&
                  currentUser.can_see_ip === false
                ) {
                  return false;
                }
                return (
                  subLink.moderator ||
                  (!subLink.settings_area && !subLink.settings_category)
                );
              }),
            };
          }),
      }))
      .filter((section) => section.links.length > 0);
  }

  return navMap;
}

export function buildAdminNavIndex(context) {
  const cached = context?.sessionCache?.get("adminNavIndex");
  if (cached) {
    return cached;
  }

  if (!context?.currentUser?.staff) {
    return {
      pages: [],
      settingPageMap: { areas: {}, categories: {} },
      pluginsMap: {},
    };
  }

  const safeMode = Boolean(context.session?.get?.("safe_mode"));
  const pluginsMap = context.currentUser.admin
    ? buildPluginsMap(context.router, safeMode)
    : {};
  const navMap = buildFullNavMap(context, pluginsMap, safeMode);

  const topPages = [];
  const subPages = [];
  const settingPageMap = { areas: {}, categories: {} };
  const seenIds = new Set();

  const recordSettingPage = (navLink, navUrl) => {
    if (!navLink.settings_area && !navLink.settings_category) {
      return;
    }

    const pageURL = navLink.multi_tabbed ? `${navUrl}/settings` : navUrl;
    if (navLink.settings_area && !settingPageMap.areas[navLink.settings_area]) {
      settingPageMap.areas[navLink.settings_area] = pageURL;
    }
    if (
      navLink.settings_category &&
      !settingPageMap.categories[navLink.settings_category]
    ) {
      settingPageMap.categories[navLink.settings_category] = pageURL;
    }
  };

  const addPageItem = (
    { navLink, url, label, linkLabel, parentLabel, parentIcon, sectionLabel },
    targetPages
  ) => {
    const id = `admin:page:${navLink.name || url}`;
    if (seenIds.has(id)) {
      return;
    }
    seenIds.add(id);

    const description = resolveDescription(navLink.description);

    targetPages.push({
      id,
      label,
      subtitle: description || i18n("command_center.subtitles.admin_page"),
      icon: navLink.icon || parentIcon || "wrench",
      url,
      group: "admin",
      modes: ["default", "admin"],
      keywords: [
        ...resolveLinkKeywords(navLink.keywords),
        ...(navLink.extraKeywords || []),
        linkLabel,
        parentLabel,
        sectionLabel,
        url,
        description,
        "admin",
      ].filter(Boolean),
    });
  };

  for (const section of navMap) {
    const sectionLabel = resolveLabel(section);

    for (const link of section.links || []) {
      const url = resolveLinkUrl(
        link,
        context.router,
        link.fallbackRouteModels
      );
      if (!url) {
        continue;
      }

      recordSettingPage(link, url);

      const linkLabel = resolveLabel(link);
      if (!linkLabel) {
        continue;
      }

      const parentLabel =
        sectionLabel && sectionLabel !== linkLabel
          ? `${sectionLabel} › ${linkLabel}`
          : linkLabel;

      addPageItem(
        {
          navLink: link,
          url,
          label: parentLabel,
          linkLabel,
          parentIcon: link.icon,
          sectionLabel,
        },
        topPages
      );

      for (const subLink of link.links || []) {
        const subUrl = resolveLinkUrl(
          subLink,
          context.router,
          subLink.fallbackRouteModels
        );
        if (!subUrl) {
          continue;
        }

        recordSettingPage(subLink, subUrl);

        const subLabel = resolveLabel(subLink);
        if (!subLabel) {
          continue;
        }

        addPageItem(
          {
            navLink: subLink,
            url: subUrl,
            label: `${parentLabel} › ${subLabel}`,
            linkLabel: subLabel,
            parentLabel,
            parentIcon: link.icon,
            sectionLabel,
          },
          subPages
        );
      }
    }
  }

  const pages = [...topPages, ...subPages];
  const result = { pages, settingPageMap, pluginsMap };
  context?.sessionCache?.set("adminNavIndex", result);
  return result;
}

// Pages for links outside today's nav map, e.g. the new navigation's Other
// section.
export function formatAdminLinkPages(links, context, sectionLabel) {
  return links.flatMap((link) => {
    const url = resolveLinkUrl(link, context.router, link.fallbackRouteModels);
    const label = resolveLabel(link);
    if (!url || !label) {
      return [];
    }

    const description = resolveDescription(link.description);
    return {
      id: `admin:page:${link.name || url}`,
      label,
      subtitle: description || i18n("command_center.subtitles.admin_page"),
      icon: link.icon || "wrench",
      url,
      group: "admin",
      modes: ["default", "admin"],
      keywords: [
        ...resolveLinkKeywords(link.keywords),
        label,
        sectionLabel,
        url,
        description,
        "admin",
      ].filter(Boolean),
    };
  });
}

export function formatAdminReportItem(report) {
  const description = stripHtml(report.description);

  return {
    id: `admin:report:${report.type}`,
    label: report.title,
    subtitle: description || i18n("command_center.subtitles.admin_report"),
    icon: "chart-bar",
    url: getURL(`/admin/reports/${encodeURIComponent(report.type)}`),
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

export function formatAdminSettingItem(
  setting,
  { router, pluginsMap, settingPageMap }
) {
  const dasherizedPluginName = setting.plugin?.replaceAll("_", "-");
  const plugin = dasherizedPluginName
    ? pluginsMap?.[dasherizedPluginName]
    : null;

  let rootLabel = "";
  if (setting.plugin) {
    rootLabel = plugin?.admin_route?.label
      ? resolveLabel({
          label: plugin.admin_route.label,
          text: plugin.humanized_name,
        })
      : i18n("admin.plugins.title");
  } else if (setting.primary_area) {
    const areaTitle = lookupTranslation(
      `admin.config.${setting.primary_area}.title`
    );
    const categoryTitle = setting.category
      ? lookupTranslation(`admin.site_settings.categories.${setting.category}`)
      : "";
    rootLabel = areaTitle || categoryTitle || "";
  } else if (setting.category) {
    const categoryTitle = lookupTranslation(
      `admin.site_settings.categories.${setting.category}`
    );
    rootLabel = categoryTitle || "";
  }

  const settingName = setting.humanized_name || setting.setting;
  const label = rootLabel ? `${rootLabel} › ${settingName}` : settingName;

  let url;
  if (setting.plugin) {
    if (plugin?.admin_route?.use_new_show_route) {
      try {
        url = router.urlFor(
          "adminPlugins.show.settings",
          plugin.admin_route.location,
          { queryParams: { filter: setting.setting } }
        );
      } catch {
        url = appendQueryParam(
          getURL(
            `/admin/plugins/${encodeURIComponent(plugin.admin_route.location)}/settings`
          ),
          "filter",
          setting.setting
        );
      }
    } else {
      const settingPluginCategoryName = setting.plugin.replaceAll("-", "_");
      url = appendQueryParam(
        getURL(
          `/admin/site_settings/category/${encodeURIComponent(settingPluginCategoryName)}`
        ),
        "filter",
        setting.setting
      );
    }
  } else if (
    setting.primary_area &&
    settingPageMap?.areas?.[setting.primary_area]
  ) {
    url = appendQueryParam(
      settingPageMap.areas[setting.primary_area],
      "filter",
      setting.setting
    );
  } else if (
    setting.category &&
    settingPageMap?.categories?.[setting.category]
  ) {
    url = appendQueryParam(
      settingPageMap.categories[setting.category],
      "filter",
      setting.setting
    );
  } else {
    url = appendQueryParam(
      getURL("/admin/site_settings/category/all_results"),
      "filter",
      setting.setting
    );
  }

  const description = stripHtml(setting.description);

  return {
    id: `admin:setting:${setting.setting}`,
    label,
    subtitle: description || i18n("command_center.subtitles.admin_setting"),
    icon: "gear",
    url,
    group: "admin_settings",
    modes: ["default", "admin"],
    keywords: [
      setting.setting,
      setting.setting?.replaceAll("_", " "),
      setting.humanized_name,
      rootLabel,
      description,
      ...(setting.keywords || []),
      "setting",
      "site setting",
    ].filter(Boolean),
  };
}

// New admin navigation: a setting is named by its feature tab (or its plugin or
// category when it has none) and opens in All settings.
export function formatAdminAllSettingsItem(setting, settingTitles) {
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
      `/admin/customize/${isComponent ? "components" : "themes"}/${themeOrComponent.id}`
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
