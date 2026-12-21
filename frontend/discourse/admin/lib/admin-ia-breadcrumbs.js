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
