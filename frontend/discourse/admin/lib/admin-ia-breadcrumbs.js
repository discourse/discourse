// Spike: the breadcrumb trail of a feature in the new admin navigation.
import { findAdminIaSection } from "discourse/admin/lib/admin-ia-registry";
import { MODERATION_SECTION } from "discourse/lib/admin-ia-moderation";

// Moderators reach features that live elsewhere through Moderation, their
// only section, so their trail goes through it too.
export function featureBreadcrumbs(section, item, user) {
  const parent =
    !user?.admin && section.id !== MODERATION_SECTION
      ? (findAdminIaSection(MODERATION_SECTION, user) ?? section)
      : section;
  const crumbs = [{ label: parent.name, path: `/admin/features/${parent.id}` }];
  if (item) {
    crumbs.push({
      label: item.name,
      path: `/admin/features/${section.id}/${item.id}`,
    });
  }
  return crumbs;
}
