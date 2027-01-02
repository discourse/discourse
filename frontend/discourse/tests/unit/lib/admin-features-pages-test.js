import { module, test } from "qunit";
import { recentPages, withinDays } from "discourse/lib/admin-features-pages";

const DAY = 24 * 60 * 60 * 1000;
const now = Date.UTC(2026, 11, 16);
const visit = (url, daysAgo) => ({ url, title: url, at: now - daysAgo * DAY });

module("Unit | Lib | admin features pages", function () {
  test("recentPages ranks by frequency, decaying with age", function (assert) {
    const visits = [
      visit("/old-favorite", 6),
      visit("/old-favorite", 6),
      visit("/old-favorite", 6),
      visit("/today", 0),
      visit("/yesterday", 1),
      visit("/stale", 15),
    ];

    // today: 1, yesterday: 0.79, three visits six days ago: 3 × 0.25 = 0.75
    assert.deepEqual(
      recentPages(visits, { now }).map((p) => p.url),
      ["/today", "/yesterday", "/old-favorite"]
    );
  });

  test("recentPages skips excluded pages and respects the limit", function (assert) {
    const visits = [visit("/a", 0), visit("/b", 0), visit("/c", 0)];

    assert.deepEqual(
      recentPages(visits, { now, limit: 1, exclude: ["/a"] }).map((p) => p.url),
      ["/b"]
    );
  });

  test("recentPages keeps each page's latest visit", function (assert) {
    const visits = [visit("/a", 3), visit("/a", 1), visit("/a", 2)];

    assert.strictEqual(recentPages(visits, { now })[0].lastAt, now - DAY);
  });

  test("recentPages counts visits within a wider window", function (assert) {
    const visits = [visit("/a", 20), visit("/a", 1), visit("/b", 31)];

    assert.deepEqual(
      recentPages(visits, { now, days: 30 }).map((p) => [p.url, p.count]),
      [["/a", 2]]
    );
  });

  test("withinDays drops older visits", function (assert) {
    const visits = [visit("/new", 29), visit("/old", 31)];

    assert.deepEqual(
      withinDays(visits, 30, now).map((v) => v.url),
      ["/new"]
    );
  });
});
