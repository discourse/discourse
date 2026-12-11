import { setOwner } from "@ember/owner";
import getURL from "discourse/lib/get-url";
import CommonCommunitySection from "discourse/lib/sidebar/common/community-section/section";
import { ADMIN_PANEL, USER_NAV_PANEL } from "discourse/lib/sidebar/panels";
import {
  getCustomCategoryLockIcon,
  getCustomCategorySectionLinkPrefix,
} from "discourse/lib/sidebar/user/categories-section/category-section-link";
import AdminCommunitySection from "discourse/lib/sidebar/user/community-section/admin-section";
import PMTagSectionLink from "discourse/lib/sidebar/user/tags-section/pm-tag-section-link";
import { getUserNavLinksForUser } from "discourse/lib/sidebar/user-nav-sidebar";
import { defaultHomepage } from "discourse/lib/utilities";
import NavItem, { ExtraNavItem } from "discourse/models/nav-item";
import {
  buildTagUrl,
  sanitizeCommandUrl,
} from "discourse/static/command-center/url-utils";
import I18n, { i18n } from "discourse-i18n";

const TOP_MENU_ICONS = {
  latest: "list",
  new: "circle-plus",
  unread: "circle",
  unseen: "circle-dot",
  hot: "fire",
  top: "chart-bar",
  categories: "layer-group",
  posted: "reply",
  bookmarks: "bookmark",
  read: "check",
};

const PRIMARY_TOP_MENU_ORDER = ["latest", "new", "categories"];
const PRIMARY_TOP_MENU_SET = new Set(PRIMARY_TOP_MENU_ORDER);

function lookupTranslation(key) {
  const value = I18n.findTranslationWithFallback(key, {});
  return typeof value === "string" ? value : null;
}

function normalizeUrl(url) {
  if (!url) {
    return null;
  }

  const trimmed = url.trim();
  if (trimmed === "/") {
    return "/";
  }

  return trimmed.replace(/\/+$/, "");
}

function resolveLinkUrl(link, router) {
  let rawUrl = null;
  if (link.href) {
    rawUrl = link.href;
  } else if (link.value) {
    rawUrl = link.value;
  } else if (link.route) {
    try {
      const models = link.models ?? (link.model != null ? [link.model] : []);
      const options = link.query ? [{ queryParams: link.query }] : [];
      rawUrl = router.urlFor(link.route, ...models, ...options);
    } catch {
      return null;
    }
  }

  return sanitizeCommandUrl(rawUrl);
}

function collectPanelSectionItems(
  section,
  owner,
  router,
  items,
  parentLabel = null
) {
  if (!section || section.displaySection === false) {
    return;
  }

  const sectionTitle = section.text || parentLabel;

  if (Array.isArray(section.items)) {
    for (const entry of section.items) {
      if (entry.type === "section" && entry.section) {
        try {
          const ChildSection = entry.section;
          const childInstance = new ChildSection();
          setOwner(childInstance, owner);
          collectPanelSectionItems(
            childInstance,
            owner,
            router,
            items,
            sectionTitle
          );
          childInstance.teardown?.();
        } catch {
          // Ignore sections that require active route state outside their route.
        }
      } else if (entry.type === "link" && entry.link) {
        addPanelLink(entry.link, sectionTitle, router, items);
      }
    }
  } else {
    const sectionLinks = [
      ...(section.links || []),
      ...(section.moreLinks || []),
    ];
    for (const link of sectionLinks) {
      addPanelLink(link, sectionTitle, router, items);
    }
  }
}

function addPanelLink(link, sectionTitle, router, items) {
  if (!link || link.shouldDisplay === false) {
    return;
  }

  const url = resolveLinkUrl(link, router);
  const text =
    typeof link.text === "string"
      ? link.text.trim()
      : link.text
          ?.toString()
          .replace(/<[^>]*>/g, "")
          .trim() || (typeof link.title === "string" ? link.title.trim() : "");
  if (!url || !text) {
    return;
  }

  const keywords = [
    text,
    sectionTitle,
    ...(link.keywords?.navigation || []),
  ].filter(Boolean);

  items.push({
    id: `sidebar:${link.name || url}`,
    label: text,
    subtitle: sectionTitle || undefined,
    icon:
      link.prefixType === "icon" || !link.prefixType
        ? link.prefixValue || "arrow-right"
        : "arrow-right",
    url,
    group: "navigation",
    modes: ["default"],
    keywords,
  });
}

function collectCoreDiscoveryItems(context) {
  const { currentUser, router, site, siteSettings } = context;
  const discoverySubtitle = i18n("command_center.subtitles.discovery");
  const items = [
    {
      id: "nav:home",
      label: i18n("home"),
      subtitle: discoverySubtitle,
      icon: "house",
      url: getURL("/"),
      group: "navigation",
      modes: ["default"],
      primaryNav: true,
      keywords: ["home", "homepage", "index", defaultHomepage()].filter(
        Boolean
      ),
    },
  ];

  if (currentUser?.staff) {
    items.push({
      id: "nav:admin",
      label: i18n("admin_title"),
      icon: "wrench",
      url: getURL("/admin"),
      group: "navigation",
      modes: ["default"],
      primaryNav: true,
      keywords: ["admin", "open admin", "settings", "dashboard"],
    });
  }

  const topMenuSetting =
    siteSettings?.top_menu || "latest|new|unread|hot|categories";
  const allowedAnonymousItems = site?.anonymous_top_menu_items || [
    "latest",
    "top",
    "categories",
    "hot",
  ];
  const allowedUserItems = site?.top_menu_items;
  const seenFilters = new Set();
  const primaryFilterItems = new Map();
  const otherFilterItems = [];

  for (const rawEntry of topMenuSetting.split("|")) {
    const filterType = rawEntry.split(",")[0].trim();
    if (!filterType || seenFilters.has(filterType)) {
      continue;
    }
    seenFilters.add(filterType);

    if (filterType === "unread" && currentUser?.unified_new_enabled) {
      continue;
    }

    if (!currentUser) {
      if (!allowedAnonymousItems.includes(filterType)) {
        continue;
      }
    } else if (
      allowedUserItems?.length &&
      !allowedUserItems.includes(filterType)
    ) {
      continue;
    }

    let url;
    try {
      url = router.urlFor(`discovery.${filterType}`);
    } catch {
      continue;
    }

    const keyPart = filterType.replace("/", ".");
    const label = lookupTranslation(`filters.${keyPart}.title`);
    if (!label?.trim()) {
      continue;
    }

    const helpKey =
      filterType === "new" && currentUser?.unified_new_enabled
        ? "filters.unified_new.help"
        : `filters.${keyPart}.help`;
    const helpText = lookupTranslation(helpKey);
    const isPrimary = PRIMARY_TOP_MENU_SET.has(filterType);

    const item = {
      id: `nav:${filterType}`,
      label,
      subtitle: discoverySubtitle,
      icon: TOP_MENU_ICONS[filterType] || "list",
      url,
      group: "navigation",
      modes: ["default"],
      ...(isPrimary ? { primaryNav: true } : {}),
      keywords: [
        filterType,
        label,
        helpText,
        filterType === "latest" ? "topics" : null,
      ].filter(Boolean),
    };

    if (isPrimary) {
      primaryFilterItems.set(filterType, item);
    } else {
      otherFilterItems.push(item);
    }
  }

  for (const filterType of PRIMARY_TOP_MENU_ORDER) {
    const primaryItem = primaryFilterItems.get(filterType);
    if (primaryItem) {
      items.push(primaryItem);
    }
  }
  items.push(...otherFilterItems);

  const extraNavArgs = {
    siteSettings: siteSettings?.top_menu
      ? siteSettings
      : {
          ...(siteSettings || {}),
          top_menu: topMenuSetting,
        },
    category: context.category || undefined,
    tag: context.tag || undefined,
    tagId: context.tag?.id,
    noSubcategories: context.noSubcategories,
  };

  try {
    const builtNavItems = NavItem.buildList(
      context.category || undefined,
      extraNavArgs
    );

    for (const navItem of builtNavItems) {
      const url = sanitizeCommandUrl(navItem.href);
      if (!url) {
        continue;
      }

      if (navItem instanceof ExtraNavItem) {
        const rawLabel =
          navItem.displayName ||
          (navItem.name
            ? lookupTranslation(
                `filters.${navItem.name.replace("/", ".")}.title`
              )
            : null);
        if (typeof rawLabel === "string" && rawLabel.trim()) {
          const label = rawLabel.trim();
          items.push({
            id: `nav:extra:${navItem.name || url}`,
            label,
            subtitle: context.category
              ? `${discoverySubtitle} · ${context.category.name}`
              : discoverySubtitle,
            icon: "arrow-right",
            url,
            group: "navigation",
            modes: ["default"],
            keywords: [
              navItem.name,
              label,
              navItem.title,
              context.category?.name,
            ].filter(Boolean),
          });
        }
      } else if (!context.category && !context.tag && navItem.name) {
        const existingCoreItem = items.find(
          (entry) => entry.id === `nav:${navItem.name}`
        );
        if (existingCoreItem) {
          existingCoreItem.url = url;
        }
      }
    }
  } catch {
    for (const descriptor of NavItem.extraNavItemDescriptors || []) {
      try {
        if (
          descriptor.customFilter &&
          !descriptor.customFilter(context.category || null, extraNavArgs)
        ) {
          continue;
        }

        const rawHref = descriptor.customHref
          ? descriptor.customHref(context.category || null, extraNavArgs)
          : descriptor.href;
        const url = sanitizeCommandUrl(rawHref);
        const rawLabel =
          descriptor.displayName ||
          (descriptor.name
            ? lookupTranslation(
                `filters.${descriptor.name.replace("/", ".")}.title`
              )
            : null);

        if (url && typeof rawLabel === "string" && rawLabel.trim()) {
          const label = rawLabel.trim();
          items.push({
            id: `nav:extra:${descriptor.name || url}`,
            label,
            subtitle: context.category
              ? `${discoverySubtitle} · ${context.category.name}`
              : discoverySubtitle,
            icon: "arrow-right",
            url,
            group: "navigation",
            modes: ["default"],
            keywords: [
              descriptor.name,
              label,
              descriptor.title,
              context.category?.name,
            ].filter(Boolean),
          });
        }
      } catch {
        // Ignore extension descriptors that require active route context.
      }
    }
  }

  if (siteSettings?.tagging_enabled) {
    try {
      const url = router.urlFor("tags.index");
      const tagsLabel = i18n("tagging.tags");
      items.push({
        id: "nav:tags",
        label: tagsLabel,
        subtitle: discoverySubtitle,
        icon: "tags",
        url,
        group: "navigation",
        modes: ["default"],
        keywords: ["tags", tagsLabel],
      });
    } catch {
      // Ignore unavailable route.
    }
  }

  return items;
}

function collectSidebarSectionItems(context) {
  const { currentUser, owner, router, sidebarState, site } = context;
  const items = [];

  const customSections =
    currentUser?.sidebarSections || site?.anonymous_sidebar_sections || [];

  for (const sectionData of customSections) {
    if (sectionData.section_type === "community") {
      try {
        const SectionClass = currentUser?.admin
          ? AdminCommunitySection
          : CommonCommunitySection;
        const instance = new SectionClass({ section: sectionData, owner });
        const allLinks = [
          ...(instance.links || []),
          ...(instance.moreLinks || []),
        ];
        // Community sections register topicTrackingState listeners on construction.
        instance.teardown?.();

        for (const link of allLinks) {
          addPanelLink(link, sectionData.title, router, items);
        }
      } catch {
        // Ignore if community section cannot be constructed in current state.
      }
    } else if (Array.isArray(sectionData.links)) {
      for (const link of sectionData.links) {
        addPanelLink(
          {
            name: link.name,
            text: link.name,
            value: link.value,
            prefixType: "icon",
            prefixValue: link.icon || "link",
          },
          sectionData.title,
          router,
          items
        );
      }
    }
  }

  const panels = sidebarState?.panels || [];
  for (const panel of panels) {
    if (panel.key === ADMIN_PANEL || panel.key === USER_NAV_PANEL) {
      continue;
    }

    for (const SectionClass of panel.sections || []) {
      try {
        const instance = new SectionClass();
        setOwner(instance, owner);
        collectPanelSectionItems(
          instance,
          owner,
          router,
          items,
          panel.key === "main" ? null : panel.switchButtonLabel
        );
        instance.teardown?.();
      } catch {
        // Ignore panel sections that cannot be instantiated outside their context.
      }
    }
  }

  return items;
}

function buildCategoryPrefix(category, parentCategory, context) {
  const customPrefix = getCustomCategorySectionLinkPrefix(category.id);
  const prefixBadge = category.read_restricted
    ? getCustomCategoryLockIcon() || "category.restricted"
    : undefined;

  if (customPrefix?.prefixType && customPrefix?.prefixValue) {
    const normalizedType =
      customPrefix.prefixType === "span" ? "square" : customPrefix.prefixType;
    const prefixColor =
      customPrefix.prefixColor ||
      (normalizedType === "icon" ? category.color : undefined);

    return {
      prefixType: normalizedType,
      prefixValue: customPrefix.prefixValue,
      ...(prefixColor ? { prefixColor } : {}),
      ...(prefixBadge ? { prefixBadge } : {}),
    };
  }

  const rawStyleType = category.styleType || category.style_type || "square";
  const emojiEnabled = context?.siteSettings?.enable_emoji !== false;
  const styleType =
    rawStyleType === "emoji" && !emojiEnabled ? "square" : rawStyleType;

  if (styleType === "icon" && category.icon) {
    return {
      prefixType: "icon",
      prefixValue: category.icon,
      ...(category.color ? { prefixColor: category.color } : {}),
      ...(prefixBadge ? { prefixBadge } : {}),
    };
  }

  if (styleType === "emoji" && category.emoji) {
    return {
      prefixType: "emoji",
      prefixValue: category.emoji,
      ...(prefixBadge ? { prefixBadge } : {}),
    };
  }

  const squareColors = [parentCategory?.color, category.color].filter(Boolean);
  if (squareColors.length > 0) {
    return {
      prefixType: "square",
      prefixValue: squareColors,
      ...(prefixBadge ? { prefixBadge } : {}),
    };
  }

  return {};
}

function collectCategoryItems(context) {
  const { site } = context;
  const categories = site?.categories || [];
  const categoriesById = new Map(
    categories
      .filter((category) => category?.id != null)
      .map((category) => [category.id, category])
  );

  return categories.map((category) => {
    const parentCategory =
      category.parentCategory ||
      (category.parent_category_id != null
        ? categoriesById.get(category.parent_category_id)
        : null);

    return {
      id: `category:${category.id}`,
      label: category.name,
      subtitle:
        parentCategory?.name || i18n("command_center.subtitles.category"),
      icon: "hashtag",
      color: category.color,
      ...buildCategoryPrefix(category, parentCategory, context),
      url:
        sanitizeCommandUrl(category.url) ||
        getURL(`/c/${category.slug}/${category.id}`),
      group: "categories",
      modes: ["default", "entities"],
      keywords: [category.slug, parentCategory?.name, "category"].filter(
        Boolean
      ),
    };
  });
}

function collectTagItems(context) {
  const { currentUser, router, site, siteSettings } = context;
  if (!siteSettings?.tagging_enabled) {
    return [];
  }

  const seen = new Set();
  const rawTags = [
    ...(currentUser?.sidebarTags || []),
    ...(site?.top_tags || []),
  ];
  const items = [];

  for (const rawTag of rawTags) {
    const isObject = typeof rawTag === "object" && rawTag !== null;
    const id = isObject ? rawTag.id : null;
    const name = isObject ? rawTag.name : rawTag;
    const slug = isObject ? rawTag.slug || name : rawTag;
    const isPmOnly = isObject && Boolean(rawTag.pm_only);
    if (!name || seen.has(name)) {
      continue;
    }
    seen.add(name);

    const url = isPmOnly
      ? currentUser
        ? resolveLinkUrl(
            new PMTagSectionLink({ tag: rawTag, currentUser }),
            router
          )
        : null
      : buildTagUrl({ id, name, slug });
    if (!url) {
      continue;
    }

    items.push({
      id: `tag:${name}`,
      label: name,
      subtitle: i18n("command_center.subtitles.tag"),
      icon: "tag",
      url,
      group: "tags",
      modes: ["default", "entities"],
      keywords: [name, slug, "tag"].filter(Boolean),
    });
  }

  return items;
}

export const navigationProvider = {
  id: "core-navigation",
  modes: ["default", "entities"],
  priority: 10,

  getItems(_query, context) {
    const navItems = [];
    const itemsByUrl = new Map();

    const addUniqueNav = (item) => {
      const safeUrl = sanitizeCommandUrl(item.url);
      const normalized = normalizeUrl(safeUrl);
      if (!normalized) {
        return;
      }

      const existing = itemsByUrl.get(normalized);
      if (existing) {
        const extraKeywords = [
          item.label,
          ...(Array.isArray(item.keywords)
            ? item.keywords
            : item.keywords
              ? [item.keywords]
              : []),
        ].filter(Boolean);
        if (extraKeywords.length) {
          existing.keywords = Array.from(
            new Set([...(existing.keywords || []), ...extraKeywords])
          );
        }
        return;
      }

      const entry = {
        ...item,
        url: safeUrl,
        keywords: Array.isArray(item.keywords)
          ? [...item.keywords]
          : item.keywords
            ? [item.keywords]
            : [],
      };
      itemsByUrl.set(normalized, entry);
      navItems.push(entry);
    };

    collectCoreDiscoveryItems(context).forEach(addUniqueNav);
    collectSidebarSectionItems(context).forEach(addUniqueNav);

    if (context.currentUser) {
      for (const link of getUserNavLinksForUser(
        context.owner,
        context.currentUser
      )) {
        addUniqueNav({
          id: link.id,
          label: link.label,
          subtitle: link.sectionTitle || i18n("command_center.groups.user"),
          icon: link.icon || "user",
          url: link.url,
          group: "user",
          modes: ["default"],
          keywords: link.keywords,
        });
      }
    }

    return [
      ...navItems,
      ...collectCategoryItems(context),
      ...collectTagItems(context),
    ];
  },
};
