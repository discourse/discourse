// Spike (L4, PM 420271 post 97): the sidebar's Features section links to a
// page of cards per group (Appearance, Community…). A group's id is its own
// section's: its page shows that section's features, and each `card` section
// (Moderation, Spaces…) as one card that opens its own page of cards.

import { placeAfter } from "discourse/lib/admin-ia-plugin-features";
import {
  ADMIN_IA_HIDDEN_ITEMS,
  ADMIN_IA_NAV_GROUPS,
} from "discourse/lib/admin-ia-sections";

export function adminIaGroups() {
  return ADMIN_IA_NAV_GROUPS;
}

// The group a section's pages belong to.
export function adminIaGroupOf(sectionId) {
  return ADMIN_IA_NAV_GROUPS.find((group) =>
    group.entries.some((entry) => entry.section === sectionId)
  );
}

// A section as a card: it opens the section's page, and lists its features.
function sectionCard(section) {
  return {
    id: section.id,
    icon: section.icon,
    name: section.name,
    description: section.description,
    sectionCard: true,
    features: section.items
      .filter((item) => !item.shortcut)
      .map(({ id, name }) => ({ id, name })),
  };
}

// The cards on `group`'s page, from `sections` as the viewer sees them.
export function adminIaGroupCards(group, sections) {
  const cards = [];
  const placed = [];
  for (const entry of group.entries) {
    const section = sections.find((s) => s.id === entry.section);
    if (!section?.items.length) {
      continue;
    }
    if (entry.card && section.id !== group.id) {
      const card = { id: section.id, entry: sectionCard(section) };
      entry.after
        ? placed.push({ after: entry.after, entry: card })
        : cards.push(card);
      continue;
    }
    cards.push(
      ...section.items
        .filter((item) => !ADMIN_IA_HIDDEN_ITEMS.includes(item.id))
        .map((item) => ({ id: item.id, entry: item }))
    );
  }
  return placeAfter(cards, placed).map(({ entry }) => entry);
}
