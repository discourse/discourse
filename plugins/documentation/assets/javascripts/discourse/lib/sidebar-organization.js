import { i18n } from "discourse-i18n";
import { MAX_LINKS_PER_SECTION, MAX_SECTIONS } from "./constants.js";
import {
  draftTopicReferences,
  fetchUnindexedTopics,
} from "./doc-index-unindexed-topics.js";

export const NEW_SECTION = "new";

export function nextSectionTitle(titles) {
  const names = new Set(titles.map((title) => title?.trim().toLowerCase()));
  const base = i18n(
    "documentation.category_settings.sidebar_structure_editor.all_topics_section"
  );
  let label = base;
  let count = 1;
  while (names.has(label.toLowerCase())) {
    label = i18n(
      "documentation.category_settings.sidebar_structure_editor.unindexed_topics.numbered_section",
      { title: base, count: ++count }
    );
  }
  return label;
}

function newSectionGroups(sections, topics) {
  const titles = sections.map((section) => section.title);
  const groups = [];
  for (let i = 0; i < topics.length; i += MAX_LINKS_PER_SECTION) {
    const label = nextSectionTitle(titles);
    titles.push(label);
    groups.push({ label, topics: topics.slice(i, i + MAX_LINKS_PER_SECTION) });
  }
  return groups;
}

export async function bulkAddProposal(editor, cancelled) {
  const references = draftTopicReferences(editor.sections);
  const sections = editor.allSections;
  const destinations = editor.unindexedDestinations.map((option) => ({
    ...option,
    capacity:
      option.value === NEW_SECTION
        ? (MAX_SECTIONS - sections.length) * MAX_LINKS_PER_SECTION
        : MAX_LINKS_PER_SECTION - option.linkCount,
  }));
  const maxCapacity = Math.max(0, ...destinations.map((d) => d.capacity));
  const missing = new Map();
  let page = 0;
  let hasMore;
  do {
    const batch = await fetchUnindexedTopics(editor.args.categoryId, {
      references,
      page,
    });
    if (cancelled()) {
      return [];
    }
    for (const topic of batch.topics) {
      missing.set(topic.id, topic);
    }
    if (missing.size > maxCapacity) {
      throw new Error(i18n("documentation.organize.capacity"));
    }
    hasMore = batch.hasMore;
    page++;
  } while (hasMore);

  if (!missing.size) {
    return [];
  }
  const topics = [...missing.values()];
  return destinations
    .filter((option) => option.capacity >= topics.length)
    .map(({ value, label, path }) => ({
      value,
      label: path ?? label,
      groups:
        value === NEW_SECTION
          ? newSectionGroups(sections, topics)
          : [{ label: path, topics }],
    }));
}
