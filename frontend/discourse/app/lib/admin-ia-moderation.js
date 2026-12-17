// Spike: Moderation is the one place that lists everything moderators can
// use. Features moderators can use that live in another section (core or
// plugin) show up there as shortcuts to their home.

export const MODERATION_SECTION = "moderation";

// `sections`: [{ id, items: [{ id, moderator, shortcut, canonicalItem }] }].
// Returns `{ section, item }` for each feature Moderation should point at.
export function moderatorShortcuts(sections) {
  const moderation = sections.find((s) => s.id === MODERATION_SECTION);
  const listed = new Set(
    (moderation?.items ?? []).map((item) => item.canonicalItem ?? item.id)
  );

  return sections
    .filter((section) => section.id !== MODERATION_SECTION)
    .flatMap((section) =>
      section.items
        .filter(
          (item) => item.moderator && !item.shortcut && !listed.has(item.id)
        )
        .map((item) => ({ section, item }))
    );
}

// Moderation's features for admins: what moderators can use (its own and the
// shortcuts) first, then what only admins can.
export function moderationGroups(items) {
  return [
    { id: "moderators", items: items.filter((item) => item.moderator) },
    { id: "admins", items: items.filter((item) => !item.moderator) },
  ].filter((group) => group.items.length);
}
