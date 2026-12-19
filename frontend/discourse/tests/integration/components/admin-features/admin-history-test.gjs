import { click, fillIn, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminHistory from "discourse/admin/components/admin-history";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";

const DAY = 24 * 60 * 60 * 1000;

module("Integration | Component | AdminHistory", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.owner.lookup("service:admin-features-history").visits = [
      { url: "/admin/features/appearance", title: "Appearance", at: 1 },
      { url: "/admin/users/list/active", title: "Users › All users", at: 2 },
    ].map((visit) => ({ ...visit, icon: "users", at: Date.now() - visit.at }));
  });

  test("lists visited pages, filters and clears", async function (assert) {
    pretender.delete("/admin/features/history.json", () => response({}));
    await render(<template><AdminHistory /></template>);

    assert.dom(".admin-feature-tile__title").exists({ count: 2 }, "all pages");

    await fillIn(".admin-history__filter", "appear");
    assert
      .dom(".admin-feature-tile__title")
      .exists({ count: 1 }, "filtered by title");
    assert.dom(".admin-feature-tile__title").hasText("Appearance");

    await click(".admin-history__clear");
    assert.dom(".admin-history__empty").exists("cleared");
  });

  test("ranks pages by how often they were visited lately, with counts", async function (assert) {
    const visit = (url, daysAgo) => ({
      url,
      title: url,
      icon: "gear",
      at: Date.now() - daysAgo * DAY,
    });
    this.owner.lookup("service:admin-features-history").visits = [
      visit("/admin/often", 2),
      visit("/admin/often", 2),
      visit("/admin/often", 1),
      visit("/admin/once", 0),
      visit("/admin/long-ago", 31),
    ];

    await render(<template><AdminHistory /></template>);

    assert.dom(".admin-feature-tile").exists({ count: 2 }, "30 days only");
    assert
      .dom(".admin-feature-tile__title")
      .hasText("/admin/often", "most visited first");
    assert
      .dom(".admin-feature-tile__meta")
      .includesText("3 visits", "with its visit count");
  });

  test("keeps the history when clearing fails", async function (assert) {
    pretender.delete("/admin/features/history.json", () => response(500, {}));
    await render(<template><AdminHistory /></template>);

    await click(".admin-history__clear");

    assert
      .dom(".admin-feature-tile__title")
      .exists({ count: 2 }, "pages still listed");
  });
});
