// Spike: the breadcrumb trail of a feature in the new admin navigation.
import { findAdminIaSection } from "discourse/admin/lib/admin-ia-registry";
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

// Admins' trail follows the sidebar: the page of cards a feature is on, then
// the feature (Admin › Writing › Composer), or the feature alone when the
// sidebar links to it (Admin › Search). Moderators reach features that live
// elsewhere through Moderation, their only section, so their trail goes
// through it instead; a group's own page ends with that group.
export function featureBreadcrumbs(section, item, user) {
  let crumbs;
  if (user?.admin) {
    crumbs = item && underAdmin(section, item) ? [] : [crumb(section)];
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
