// Spike: helpers for an admin's own page lists (history, favorites). Pages
// are `{ url, title, icon }`.

const DAY = 24 * 60 * 60 * 1000;

// Pages visited in the last two weeks, most-used and most-recent first: each
// visit counts 0.5^(age in days / 3). `lastAt` is the latest visit.
export function recentPages(
  visits,
  { now = Date.now(), limit = 3, exclude = [] } = {}
) {
  const pages = new Map();

  for (const visit of visits) {
    const age = (now - visit.at) / DAY;
    if (age > 14 || exclude.includes(visit.url)) {
      continue;
    }
    const page = pages.get(visit.url) ?? { ...visit, score: 0, lastAt: 0 };
    page.score += 0.5 ** (age / 3);
    page.lastAt = Math.max(page.lastAt, visit.at);
    pages.set(visit.url, page);
  }

  return [...pages.values()].sort((a, b) => b.score - a.score).slice(0, limit);
}

export function withinDays(visits, days, now = Date.now()) {
  return visits.filter((visit) => now - visit.at <= days * DAY);
}
