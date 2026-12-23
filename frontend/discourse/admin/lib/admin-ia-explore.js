import { recentOnHome } from "discourse/admin/components/admin-history";
import { featureUrl } from "discourse/admin/lib/admin-ia-destination";
import { featureTabForRoute } from "discourse/admin/lib/admin-ia-feature-route";
import { visibleAdminIaSections } from "discourse/admin/lib/admin-ia-registry";
import { adminIaHiddenItems } from "discourse/lib/admin-ia-sections";
import getURL from "discourse/lib/get-url";
import { hashString } from "discourse/lib/hash";

// The date of the most recent Sunday (UTC, so everyone has the same week).
function latestSunday(now) {
  const date = new Date(now);
  date.setUTCDate(date.getUTCDate() - date.getUTCDay());
  return date.toISOString().slice(0, 10);
}

// Spreads a hash over all 32 bits (MurmurHash3's last step), as hashString
// alone would keep much of one week's order in the next.
/* eslint-disable no-bitwise */
function scatter(hash) {
  hash = Math.imul(hash ^ (hash >>> 16), 0x85ebca6b);
  hash = Math.imul(hash ^ (hash >>> 13), 0xc2b2ae35);
  return (hash ^ (hash >>> 16)) >>> 0;
}

const weeklyRank = (id, week) => scatter(hashString(id) ^ scatter(week));
/* eslint-enable no-bitwise */

// The feature an admin page belongs to, wherever its tabs open.
function featureIdFor(url, router) {
  const route = router.recognize(getURL(url));
  return (
    (route && featureTabForRoute(route)?.item.id) ??
    url.match(/^\/admin\/features\/([^/?]+)/)?.[1]
  );
}

/**
 * The features Home's Explore picks from, first ones first: every one with a
 * card that `user` can open, without those in Recent, in a random order that
 * holds from Sunday to Saturday.
 *
 * @param {{ user: Object, visits: Array<Object>, router: Object, now?: number }} options
 * @returns {Array<Object>} pages for AdminFeatureTile
 */
export function explorePages({ user, visits, router, now = Date.now() }) {
  const week = hashString(latestSunday(now));
  const excluded = [
    ...adminIaHiddenItems(),
    ...recentOnHome(visits).map(({ url }) => featureIdFor(url, router)),
  ];

  return visibleAdminIaSections(user)
    .flatMap((section) => section.items)
    .filter(
      (item) =>
        !item.shortcut && item.tabs.length && !excluded.includes(item.id)
    )
    .sort((a, b) => weeklyRank(a.id, week) - weeklyRank(b.id, week))
    .map((item) => ({
      id: item.id,
      url: featureUrl(item),
      icon: item.icon,
      title: item.name,
      description: item.description,
    }));
}
