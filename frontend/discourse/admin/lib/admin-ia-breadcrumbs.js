// The breadcrumb trail of a feature in the new admin navigation.
import { featureTabUrl } from "discourse/admin/lib/admin-ia-feature-route";
import { adminIaGroupOf } from "discourse/admin/lib/admin-ia-groups";
import { localizeAdminIaSection } from "discourse/admin/lib/admin-ia-i18n";
import { MODERATION_SECTION } from "discourse/admin/lib/admin-ia-moderation";
import { findAdminIaSection } from "discourse/admin/lib/admin-ia-registry";

const crumb = (section) => ({
  label: section.name,
  path: `/admin/features/${section.id}`,
});

// Admins' trail follows the levels (L4): group, then the section when it's a
// card on the group's page, then the feature. Moderators reach features that
// live elsewhere through Moderation, their only section, so their trail goes
// through it instead.
export function featureBreadcrumbs(section, item, user) {
  let crumbs;
  if (user?.admin) {
    const group = adminIaGroupOf(section.id);
    crumbs =
      group && group.id !== section.id
        ? [crumb(localizeAdminIaSection({ id: group.id })), crumb(section)]
        : [crumb(section)];
  } else {
    const parent =
      section.id !== MODERATION_SECTION
        ? (findAdminIaSection(MODERATION_SECTION, user) ?? section)
        : section;
    crumbs = [crumb(parent)];
  }
  if (item) {
    crumbs.push({
      label: item.name,
      path: featureTabUrl({ section, item }),
    });
  }
  return crumbs;
}

// The tab's name where a page title or label puts it next to its feature's:
// nothing for a feature's only tab, or one named like the feature.
export function tabNameInFeature(item, tab) {
  return item.tabs.length > 1 && tab.name !== item.name ? tab.name : null;
}

// A page title's parts for a tab: its name, then its feature's.
export function titleInFeature({ item, tab }) {
  return [tabNameInFeature(item, tab), item.name].filter(Boolean);
}
