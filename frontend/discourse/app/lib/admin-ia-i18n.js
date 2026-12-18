// Spike: names and descriptions for the admin IA registry, which only keeps
// ids. Like site settings, the strings are keyed by id, here under
// `admin.new_navigation.registry` (generated). Plugin features bring their own
// strings, which win.
import I18n from "discourse-i18n";

const scope = "admin.new_navigation.registry";
const lookup = (path) => I18n.lookup(`${scope}.${path}`);
const key = (id) => id.replaceAll("-", "_");

export function localizeAdminIaSection(section) {
  const strings = lookup(`sections.${key(section.id)}`);
  return {
    name: strings?.name ?? section.id,
    description: strings?.description ?? "",
    ...section,
  };
}

export function localizeAdminIaItem(item, sectionName) {
  const strings = lookup(`items.${key(item.id)}`);
  return {
    name: strings?.name ?? item.id,
    description: strings?.description ?? "",
    ...item,
    ...(item.shortcut &&
      sectionName && {
        canonicalSectionName: sectionName(item.canonicalSection),
      }),
    tabs: item.tabs?.map((tab) => {
      const tabStrings = lookup(`tabs.${key(item.id)}.${key(tab.id)}`);
      return {
        name: tabStrings?.name ?? tab.id,
        description: tabStrings?.description,
        ...tab,
      };
    }),
  };
}
