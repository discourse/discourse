// Spike: the sidebar's headings link to a page of cards per group
// (Appearance, Features, Writing…). A group's id is its own section's: its
// page shows that section's features.

import {
  adminIaHiddenItems,
  adminIaNavGroups,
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

// A page with more than one entry (Member experience: Manage and Writing)
// shows each under a heading: the entry's `heading`, else its section's name.
export function adminIaGroupParts(group, sections) {
  return group.entries
    .map((entry) => {
      const section = sections.find((s) => s.id === entry.section);
      return {
        id: entry.section,
        title: entry.heading
          ? i18n(`admin.new_navigation.registry.headings.${entry.heading}`)
          : section?.name,
        items:
          section?.items.filter(
            (item) => !adminIaHiddenItems().includes(item.id)
          ) ?? [],
      };
    })
    .filter((part) => part.items.length);
}
