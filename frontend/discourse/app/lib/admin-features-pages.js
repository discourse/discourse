// Spike: helpers for an admin's own page lists (history, favorites). Pages
// are `{ url, title, icon }`.

const DAY = 24 * 60 * 60 * 1000;

// Pages visited in the last `days` (two weeks by default), most-used and
// most-recent first: each visit counts 0.5^(age in days / 3). `lastAt` is the
// latest visit and `count` the number of visits in the window.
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
    const page = pages.get(visit.url) ?? { score: 0, count: 0, lastAt: 0 };
    page.score += 0.5 ** (age / 3);
    page.count++;
    // The latest visit has the name the page goes by now.
    if (visit.at >= page.lastAt) {
      Object.assign(page, visit, { lastAt: visit.at });
    }
    pages.set(visit.url, page);
  }

  return [...pages.values()].sort((a, b) => b.score - a.score).slice(0, limit);
}

export function withinDays(visits, days, now = Date.now()) {
  return visits.filter((visit) => now - visit.at <= days * DAY);
}
