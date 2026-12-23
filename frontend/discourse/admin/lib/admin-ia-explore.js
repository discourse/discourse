import { featureUrl } from "discourse/admin/lib/admin-ia-destination";
import { findAdminIaFeature } from "discourse/admin/lib/admin-ia-registry";
import { ajax } from "discourse/lib/ajax";

/**
 * Tiles for features by id (`solved`), or for one of their tabs
 * (`emoji-and-reactions/gifs`). Those `user` can't open are left out.
 *
 * @param {Array<string>} ids
 * @param {Object} user
 * @returns {Array<Object>} pages for AdminFeatureTile
 */
export function explorePages(ids, user) {
  return ids
    .map((id) => {
      const [itemId, tabId] = id.split("/");
      const item = findAdminIaFeature(itemId, user)?.item;
      const tab = tabId && item?.tabs.find((t) => t.id === tabId);
      if (!item || (tabId && !tab)) {
        return;
      }
      return {
        url: tab ? `/admin/features/${id}` : featureUrl(item),
        icon: item.icon,
        title: tab ? `${item.name} › ${tab.name}` : item.name,
        description: tab?.description ?? item.description,
      };
    })
    .filter(Boolean);
}

/**
 * What Explore lists: features that are off or not used yet, in this week's
 * random order (see AdminUnusedFeatures). Home shows the first few.
 */
export async function loadExplorePages(user) {
  const { features } = await ajax("/admin/features/explore.json");
  return explorePages(features, user);
}
