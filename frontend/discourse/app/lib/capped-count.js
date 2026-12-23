import { i18n } from "discourse-i18n";

const MAX_DISPLAYED_COUNT = 99;

export default function cappedCount(count) {
  return count > MAX_DISPLAYED_COUNT ? `${MAX_DISPLAYED_COUNT}+` : count;
}

/**
 * Translates a text with a count. Past 99 it uses the `<key>_capped`
 * translation, since "99+" can't pick a plural form.
 *
 * @param {string} key
 * @param {number} count
 * @returns {string}
 */
export function cappedCountText(key, count) {
  const capped = cappedCount(count);
  return i18n(capped === count ? key : `${key}_capped`, { count: capped });
}
