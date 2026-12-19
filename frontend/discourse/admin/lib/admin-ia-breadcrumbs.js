// Spike: the breadcrumb trail of a feature in the new admin navigation.
import { findAdminIaSection } from "discourse/admin/lib/admin-ia-registry";
import { adminIaGroupOf } from "discourse/lib/admin-ia-groups";
import { localizeAdminIaSection } from "discourse/lib/admin-ia-i18n";
import { MODERATION_SECTION } from "discourse/lib/admin-ia-moderation";

const crumb = (section) => ({
  label: section.name,
  path: `/admin/features/${section.id}`,
});

// Admins' trail follows the levels (L4): group, then the section when it's a
// card on the group's page, then the feature. Moderators reach features that
// live elsewhere through Moderation, their only section, so their trail goes
// through it instead; a group's own page ends with that group.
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
      item && section.id !== MODERATION_SECTION
        ? (findAdminIaSection(MODERATION_SECTION, user) ?? section)
        : section;
    crumbs = [crumb(parent)];
  }
  if (item) {
    crumbs.push({
      label: item.name,
      path: `/admin/features/${section.id}/${item.id}`,
    });
  }
  return crumbs;
}
