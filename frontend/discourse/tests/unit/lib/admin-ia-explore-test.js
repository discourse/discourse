import { module, test } from "qunit";
import { explorePages } from "discourse/admin/lib/admin-ia-explore";
import { i18n } from "discourse-i18n";

module("Unit | Lib | admin IA explore", function () {
  test("turns suggestions into tiles", function (assert) {
    const pages = explorePages([
      { kind: "review_backlog", count: 3 },
      { kind: "searches_without_results", terms: ["kittens", "sso"] },
      { kind: "feature_off", setting: "enable_badges" },
      { kind: "feature_off", setting: "enable_gifs" },
    ]);

    assert.deepEqual(
      pages.map((p) => p.url),
      [
        "/review",
        "/admin/logs/search_logs",
        "/admin/features/recognition/badges",
        "/admin/features/writing/emoji-and-reactions/gifs",
      ]
    );
    assert.strictEqual(
      pages[0].title,
      i18n("admin.new_navigation.explore.review_backlog.title", { count: 3 })
    );
    assert.strictEqual(pages[1].description, "“kittens”, “sso”");
  });

  test("skips unknown kinds and settings the registry doesn't place", function (assert) {
    assert.deepEqual(
      explorePages([
        { kind: "something_new" },
        { kind: "feature_off", setting: "not_a_feature" },
      ]),
      []
    );
  });
});
