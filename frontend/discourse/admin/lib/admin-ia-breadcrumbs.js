// Spike: the breadcrumb trail of a feature in the new admin navigation.
import {
  findAdminIaPage,
  findAdminIaSection,
} from "discourse/admin/lib/admin-ia-registry";
import { adminIaGroupOf } from "discourse/lib/admin-ia-groups";
import { MODERATION_SECTION } from "discourse/lib/admin-ia-moderation";
import { adminIaNavSidebar } from "discourse/lib/admin-ia-sections";

const crumb = (section) => ({
  label: section.name,
  path: `/admin/features/${section.id}`,
});

// A feature the sidebar links to straight (Search, Security…), or one whose
// page of cards the sidebar doesn't link to (Updates, on Home).
function underAdmin(section, item) {
  const links = adminIaNavSidebar().flatMap((heading) => heading.links);
  const group = adminIaGroupOf(section.id);
  return (
    links.some((link) => link.item === item.id) ||
    !links.some((link) => group && link.group === group.id)
  );
}

// The page of cards the sidebar links to for a section: Appearance for
// Branding, or the section's own.
function sidebarPage(section, user) {
  const group = adminIaGroupOf(section.id);
  return (group && findAdminIaPage(group.id, user)) ?? section;
}

// Admins' trail follows the sidebar: the page of cards it links to, then the
// feature (Admin › Appearance › Logo) or the part of that page (Admin ›
// Appearance › Branding). A feature the sidebar links to stands alone (Admin ›
// Workflows). Moderators reach features that live elsewhere through
// Moderation, their only section, so their trail goes through it instead; a
// group's own page ends with that group.
export function featureBreadcrumbs(section, item, user) {
  let crumbs;
  if (user?.admin) {
    const page = sidebarPage(section, user);
    if (item) {
      crumbs = underAdmin(section, item) ? [] : [crumb(page)];
    } else {
      crumbs =
        page.id === section.id ? [crumb(page)] : [page, section].map(crumb);
    }
  } else {
    const parent =
      item && section.id !== MODERATION_SECTION
        ? (findAdminIaSection(MODERATION_SECTION, user) ?? section)
        : section;
    crumbs = [crumb(parent)];
  }
  if (item) {
    crumbs.push({
      label: item.name,
      path: `/admin/features/${item.id}`,
    });
  }
  return crumbs;
}

// The tab's name where a trail or a page title puts it next to its feature's:
// nothing for a feature's only tab, or one named like the feature.
export function tabNameInFeature(item, tab) {
  return item.tabs.length > 1 && tab.name !== item.name ? tab.name : null;
}

// A page title's parts for a tab: its name, then its feature's.
export function titleInFeature({ item, tab }) {
  return [tabNameInFeature(item, tab), item.name].filter(Boolean);
}
