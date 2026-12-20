// Spike: the tab rules the team settled (PRINCIPLES.md "Rules catalog"),
// as checks over admin IA items. QUnit runs them over core's map; the plugin
// system spec runs them over the live map with every plugin on.
import {
  adminTabKind,
  jumpsOut,
  opensElsewhere,
} from "discourse/admin/lib/admin-ia-destination";

const kinds = (item) => (item.tabs ?? []).map((tab) => adminTabKind(item, tab));

const RULES = {
  overviewFirst: (k) => !k.includes("overview") || k[0] === "overview",
  noDenseListFirst: (k) => k[0] !== "dense_list",
  advancedLastForAdmins: (k, item) =>
    !item.tabs.some((tab) => tab.advanced) ||
    (item.tabs.at(-1).advanced &&
      !item.tabs.some((tab) => tab.advanced && tab.moderator)),
  noLinkTabs: (k) => !k.includes("link"),
};

const tabIds = (items, predicate) =>
  items
    .flatMap((item) =>
      (item.tabs ?? [])
        .filter((tab) => predicate(item, tab))
        .map((tab) => `${item.id}/${tab.id}`)
    )
    .sort();

/**
 * What breaks each rule, as `item: kinds` (features) or `item/tab` (tabs).
 *
 * @param {Array<Object>} items
 * @returns {Object<string, Array<string>>}
 */
export function adminIaRuleBreaks(items) {
  const breaks = Object.fromEntries(
    Object.entries(RULES).map(([name, rule]) => [
      name,
      items
        .filter((item) => item.tabs?.length && !rule(kinds(item), item))
        .map((item) => `${item.id}: ${kinds(item).join(", ")}`),
    ])
  );
  breaks.opensElsewhere = tabIds(items, opensElsewhere);
  breaks.jumpsOut = tabIds(items, jumpsOut);
  breaks.comingSoon = items
    .filter((item) => kinds(item).includes("stub"))
    .map((item) => item.id);
  return breaks;
}
