// Spike: the sidebar's Features section links to a
// page of cards per group (Appearance, Community…). A group's id is its own
// section's: its page shows that section's features, and each `card` section
// (Moderation, Spaces…) as one card that opens its own page of cards.

import {
  adminIaHiddenItems,
  adminIaNavGroups,
} from "discourse/lib/admin-ia-sections";

export function adminIaGroups() {
  return adminIaNavGroups();
}

// The group a section's pages belong to.
export function adminIaGroupOf(sectionId) {
  return adminIaNavGroups().find((group) =>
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

// Places `{ after, entry }`s into `list` after the entry with id `after`,
// following chains (b after a, a after a feature) whatever the order they
// come in; the rest go at the end.
function placeAfter(list, entries) {
  let pending = entries;
  while (pending.length) {
    const ready = pending.filter(({ after }) =>
      list.some((x) => x.id === after)
    );
    if (!ready.length) {
      break;
    }
    ready.forEach(({ after, entry }) =>
      list.splice(list.findIndex((x) => x.id === after) + 1, 0, entry)
    );
    pending = pending.filter((e) => !ready.includes(e));
  }
  pending.forEach(({ entry }) => list.push(entry));
  return list;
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
        .filter((item) => !adminIaHiddenItems().includes(item.id))
        .map((item) => ({ id: item.id, entry: item }))
    );
  }
  return placeAfter(cards, placed).map(({ entry }) => entry);
}
