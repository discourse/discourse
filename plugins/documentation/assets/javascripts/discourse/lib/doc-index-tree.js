import getURL from "discourse/lib/get-url";

export const TOPIC_PATH = /^\/t\/(?:[^/]*[^\d/][^/]*\/)?(\d+)(?:\/\d+)?\/?$/;

export function sidebarLinkUrl(href) {
  const path = href?.split(/[?#]/, 1)[0];
  return path && TOPIC_PATH.test(path) ? getURL(href) : href;
}

export function topicLinkAttributes(topic) {
  const title = topic.title || topic.fancy_title;
  return {
    type: "topic",
    topic_id: topic.id,
    href: getURL(topic.slug ? `/t/${topic.slug}/${topic.id}` : `/t/${topic.id}`),
    title,
    topicTitle: title,
    autoTitle: true,
  };
}

export function hasSidebarLinks(items) {
  return (
    items?.some(
      (item) =>
        item.type === "link" ||
        item.links?.length ||
        hasSidebarLinks(item.items)
    ) ?? false
  );
}

export function isIndexSection(item) {
  return Array.isArray(item.items);
}

export function sectionLinks(section, items = section.items) {
  return items?.filter((item) => !isIndexSection(item)) ?? section.links;
}

export function sectionLinkCount(section, items) {
  return sectionLinks(section, items).length + (section.hiddenLinkCount ?? 0);
}

export function* sectionEntries(sections, ancestors = []) {
  for (const section of sections) {
    yield { section, ancestors };
    const children = section.items?.filter(isIndexSection) ?? [];
    yield* sectionEntries(children, [...ancestors, section]);
  }
}

export function sectionHeight(section) {
  const children = section.items.filter(isIndexSection);
  return 1 + Math.max(0, ...children.map(sectionHeight));
}
