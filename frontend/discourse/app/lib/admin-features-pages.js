const DAY = 24 * 60 * 60 * 1000;

/**
 * The pages visited in the last `days`, most-used and most-recent first: each
 * visit counts 0.5^(age in days / 3).
 *
 * @param {Array<{url: string, title: string, icon: string, at: number}>} visits
 * @param {Object} [options]
 * @param {number} [options.now] - the current time, in milliseconds
 * @param {number} [options.days] - how far back to look
 * @param {number} [options.limit] - the most pages to return
 * @param {string[]} [options.exclude] - URLs to leave out
 * @returns {Array<Object>} the visits' pages, each with `count` (its visits in
 *   the window) and `lastAt` (its latest visit)
 */
export function recentPages(
  visits,
  { now = Date.now(), days = 14, limit = 3, exclude = [] } = {}
) {
  const pages = new Map();

  for (const visit of visits) {
    const age = (now - visit.at) / DAY;
    if (age > days || exclude.includes(visit.url)) {
      continue;
    }
    const page = pages.get(visit.url) ?? {
      ...visit,
      score: 0,
      count: 0,
      lastAt: 0,
    };
    page.score += 0.5 ** (age / 3);
    page.count++;
    page.lastAt = Math.max(page.lastAt, visit.at);
    pages.set(visit.url, page);
  }

  return [...pages.values()].sort((a, b) => b.score - a.score).slice(0, limit);
}
