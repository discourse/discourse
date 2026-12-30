// Spike: names and descriptions for the admin IA registry, which only keeps
// ids. Like site settings, the strings are keyed by id, here under
// `admin.new_navigation.registry` (generated). Plugin features bring their own
// strings, which win.
import I18n from "discourse-i18n";

// A string the site's language lacks falls back like any other (to English).
const scope = "admin.new_navigation.registry";
const lookup = (path) =>
  I18n.findTranslationWithFallback(`${scope}.${path}`, {}) ?? undefined;
const key = (id) => id.replaceAll("-", "_");

export function localizeAdminIaSection(section) {
  const path = `sections.${key(section.id)}`;
  return {
    nameKey: `${scope}.${path}.name`,
    name: lookup(`${path}.name`) ?? section.id,
    description: lookup(`${path}.description`) ?? "",
    ...section,
  };
}

export function localizeAdminIaItem(item, sectionName) {
  const path = `items.${key(item.id)}`;
  return {
    nameKey: `${scope}.${path}.name`,
    name: lookup(`${path}.name`) ?? item.id,
    description: lookup(`${path}.description`) ?? "",
    ...item,
    // A shortcut to a feature of its own section names none.
    ...(item.canonicalSection &&
      sectionName && {
        canonicalSectionName: sectionName(item.canonicalSection),
      }),
    tabs: item.tabs?.map((tab) => {
      const tabPath = `tabs.${key(item.id)}.${key(tab.id)}`;
      return {
        nameKey: `${scope}.${tabPath}.name`,
        name: lookup(`${tabPath}.name`) ?? tab.id,
        description: lookup(`${tabPath}.description`),
        ...tab,
      };
    }),
  };
}
