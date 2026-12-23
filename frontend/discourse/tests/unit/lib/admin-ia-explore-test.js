import { module, test } from "qunit";
import { explorePages } from "discourse/admin/lib/admin-ia-explore";

module("Unit | Lib | admin IA explore", function () {
  const admin = { admin: true, staff: true };

  test("turns features and tabs into tiles, in order", function (assert) {
    const pages = explorePages(["emoji-and-reactions/gifs", "badges"], admin);

    assert.deepEqual(
      pages.map(({ url }) => url),
      [
        "/admin/features/emoji-and-reactions/gifs",
        "/admin/features/badges/badges",
      ]
    );
    assert.true(pages[0].title.includes(" › "));
    assert.true(pages.every(({ description }) => description));
  });

  test("skips what isn't there or the user can't open", function (assert) {
    assert.deepEqual(explorePages(["nope", "badges/nope"], admin), []);
    assert.deepEqual(
      explorePages(["webhooks"], { moderator: true, staff: true }),
      []
    );
  });
});
