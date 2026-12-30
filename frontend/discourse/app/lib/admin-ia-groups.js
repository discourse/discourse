// Spike: the sidebar's headings link to a page of cards per group
// (Appearance, Features, Writing…). A group's id is its own section's: its
// page shows that section's features.

import {
  adminIaHiddenItems,
  adminIaNavGroups,
  adminIaNavSidebar,
} from "discourse/lib/admin-ia-sections";
import { i18n } from "discourse-i18n";

export function adminIaGroups() {
  return adminIaNavGroups();
}

// The group a section's pages belong to.
export function adminIaGroupOf(sectionId) {
  return adminIaNavGroups().find((group) =>
    group.entries.some((entry) => entry.section === sectionId)
  );
}

// The cards on `group`'s page, from `sections` as the viewer sees them.
export function adminIaGroupCards(group, sections) {
  return group.entries.flatMap(
    (entry) =>
      sections
        .find((s) => s.id === entry.section)
        ?.items.filter((item) => !adminIaHiddenItems().includes(item.id)) ?? []
  );
}

const headingName = (heading) =>
  i18n(`admin.new_navigation.registry.headings.${heading}`);

// The headings on a group's page, each with its cards: one per entry (Member
// experience: Users and Writing), named by the entry's `heading`, else its
// section. Features with a `heading` (AI's) go under that one instead.
export function adminIaGroupParts(group, sections) {
  return group.entries.flatMap((entry) => {
    const section = sections.find((s) => s.id === entry.section);
    const items = (section?.items ?? []).filter(
      (item) => !adminIaHiddenItems().includes(item.id)
    );
    return [...new Set(items.map((item) => item.heading))].map((heading) => {
      const own = heading ?? entry.heading;
      return {
        id: heading ? `${entry.section}-${heading}` : entry.section,
        sectionId: entry.section,
        title: own ? headingName(own) : section.name,
        items: items.filter((item) => item.heading === heading),
      };
    });
  });
}

/**
 * The admin's hierarchy: the sidebar's headings, each with its pages of cards
 * and their features, in order. The sidebar and All settings are both built
 * from this, so a feature's place is changed in admin_features.yml only.
 *
 * @param {Array<Object>} sections - as the viewer sees them
 * @returns {Array<{id: string, pages: Array<{id: string, items: Array<Object>}>}>}
 */
export function adminIaOutline(sections) {
  return adminIaNavSidebar().map(({ id, links }) => ({
    id,
    pages: links.map(({ group: groupId }) => ({
      id: groupId,
      items: adminIaGroupParts(
        adminIaNavGroups().find((group) => group.id === groupId),
        sections
      ).flatMap((part) => part.items),
    })),
  }));
}
