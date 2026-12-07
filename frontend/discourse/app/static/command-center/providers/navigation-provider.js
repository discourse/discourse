import { setOwner } from "@ember/owner";
import getURL from "discourse/lib/get-url";
import CommonCommunitySection from "discourse/lib/sidebar/common/community-section/section";
import { ADMIN_PANEL, USER_NAV_PANEL } from "discourse/lib/sidebar/panels";
import AdminCommunitySection from "discourse/lib/sidebar/user/community-section/admin-section";
import { getUserNavLinksForUser } from "discourse/lib/sidebar/user-nav-sidebar";
import { i18n } from "discourse-i18n";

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
  if (link.href) {
    if (link.href === "#" || link.href.startsWith("#")) {
      return null;
    }
    return link.href.startsWith("/") ? getURL(link.href) : link.href;
  }

  if (link.value) {
    if (link.value === "#" || link.value.startsWith("#")) {
      return null;
    }
    return link.value.startsWith("/") ? getURL(link.value) : link.value;
  }

  if (link.route) {
    try {
      const models = link.models ?? (link.model != null ? [link.model] : []);
      const options = link.query ? [{ queryParams: link.query }] : [];
      return router.urlFor(link.route, ...models, ...options);
    } catch {
      return null;
    }
  }

  return null;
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
  const { currentUser, router, siteSettings } = context;
  const routes = [
    {
      name: "latest",
      route: "discovery.latest",
      label: i18n("filters.latest.title"),
      icon: "list",
    },
    {
      name: "top",
      route: "discovery.top",
      label: i18n("filters.top.title"),
      icon: "chart-bar",
    },
    {
      name: "categories",
      route: "discovery.categories",
      label: i18n("filters.categories.title"),
      icon: "layer-group",
    },
  ];

  if (currentUser) {
    routes.push(
      {
        name: "new",
        route: "discovery.new",
        label: i18n("filters.new.title"),
        icon: "circle-plus",
      },
      {
        name: "unread",
        route: "discovery.unread",
        label: i18n("filters.unread.title"),
        icon: "circle",
      }
    );
  }

  if (siteSettings?.tagging_enabled) {
    routes.push({
      name: "tags",
      route: "tags.index",
      label: i18n("tagging.tags"),
      icon: "tags",
    });
  }

  const items = [];
  for (const entry of routes) {
    try {
      const url = router.urlFor(entry.route);
      items.push({
        id: `nav:${entry.name}`,
        label: entry.label,
        subtitle: i18n("command_center.subtitles.discovery"),
        icon: entry.icon,
        url,
        group: "navigation",
        modes: ["default"],
        keywords: [entry.name, entry.label],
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

function collectCategoryItems(context) {
  const { site } = context;
  const categories = site?.categories || [];

  return categories.map((category) => ({
    id: `category:${category.id}`,
    label: category.name,
    subtitle:
      category.parentCategory?.name ||
      i18n("command_center.subtitles.category"),
    icon: "hashtag",
    color: category.color,
    url: category.url || getURL(`/c/${category.slug}/${category.id}`),
    group: "categories",
    modes: ["default", "entities"],
    keywords: [category.slug, category.parentCategory?.name, "category"].filter(
      Boolean
    ),
  }));
}

function collectTagItems(context) {
  const { currentUser, site, siteSettings } = context;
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
    const name = typeof rawTag === "string" ? rawTag : rawTag?.name;
    const slug = typeof rawTag === "string" ? rawTag : rawTag?.slug || name;
    if (!name || seen.has(name)) {
      continue;
    }
    seen.add(name);

    items.push({
      id: `tag:${name}`,
      label: name,
      subtitle: i18n("command_center.subtitles.tag"),
      icon: "tag",
      url: getURL(`/tag/${encodeURIComponent(slug)}`),
      group: "tags",
      modes: ["default", "entities"],
      keywords: [name, "tag"],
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
    const seenUrls = new Set();

    const addUniqueNav = (item) => {
      const normalized = normalizeUrl(item.url);
      if (!normalized || seenUrls.has(normalized)) {
        return;
      }
      seenUrls.add(normalized);
      navItems.push(item);
    };

    collectSidebarSectionItems(context).forEach(addUniqueNav);
    collectCoreDiscoveryItems(context).forEach(addUniqueNav);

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
