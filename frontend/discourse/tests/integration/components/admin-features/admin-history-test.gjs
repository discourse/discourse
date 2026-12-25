import { click, fillIn, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminHistoryPage from "discourse/admin/templates/admin-history";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { i18n } from "discourse-i18n";

const DAY = 24 * 60 * 60 * 1000;

const visit = (url, { title = url, daysAgo = 0 } = {}) => ({
  url,
  title,
  icon: "gear",
  at: new Date(Date.now() - daysAgo * DAY).toISOString(),
});

const stubVisits = (visits) =>
  pretender.get("/admin/features/history.json", () => response({ visits }));

module("Integration | Component | AdminHistory", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.owner.lookup("service:current-user").set("admin", true);
    stubVisits([
      visit("/admin/features/appearance", { title: "Appearance" }),
      visit("/admin/users/list/active", { title: "Users › All users" }),
    ]);
  });

  test("lists visited pages, filters and clears", async function (assert) {
    pretender.delete("/admin/features/history.json", () => response({}));
    await render(<template><AdminHistoryPage /></template>);

    assert.dom(".admin-feature-tile__title").exists({ count: 2 });

    await fillIn(".d-filter-controls__input", "appear");
    assert.dom(".admin-feature-tile__title").exists({ count: 1 });
    assert.dom(".admin-feature-tile__title").hasText("Appearance");

    await fillIn(".d-filter-controls__input", "nothing like it");
    assert
      .dom(".admin-history__empty")
      .includesText(i18n("admin.new_navigation.history.no_match"));

    await click(".d-filter-controls__reset");
    assert.dom(".admin-feature-tile__title").exists({ count: 2 });

    await click(".admin-history__clear");
    assert
      .dom(".admin-history__empty")
      .includesText(i18n("admin.new_navigation.history.empty"));
  });

  test("ranks pages by how often they were visited lately, with counts", async function (assert) {
    stubVisits([
      visit("/admin/often", { daysAgo: 2 }),
      visit("/admin/often", { daysAgo: 2 }),
      visit("/admin/often", { daysAgo: 1 }),
      visit("/admin/once"),
      visit("/admin/long-ago", { daysAgo: 31 }),
    ]);

    await render(<template><AdminHistoryPage /></template>);

    assert.dom(".admin-feature-tile").exists({ count: 2 }, "30 days only");
    assert.dom(".admin-feature-tile__title").hasText("/admin/often");
    assert.dom(".admin-feature-tile__meta").includesText("3 visits");
  });

  test("a page renamed since goes by its new name", async function (assert) {
    stubVisits([
      visit("/admin/badges/1", { title: "Badges › Before", daysAgo: 2 }),
      visit("/admin/badges/1", { title: "Badges › After" }),
    ]);
    await render(<template><AdminHistoryPage /></template>);

    assert.dom(".admin-feature-tile__title").hasText("Badges › After");
    assert.dom(".admin-feature-tile__meta").includesText("2 visits");

    await fillIn(".d-filter-controls__input", "after");
    assert.dom(".admin-feature-tile__meta").includesText("2 visits");

    await fillIn(".d-filter-controls__input", "before");
    assert.dom(".admin-feature-tile").doesNotExist();
  });

  test("says when it can't load, and tries again", async function (assert) {
    pretender.get("/admin/features/history.json", () => response(500, {}));
    await render(<template><AdminHistoryPage /></template>);

    assert.dom(".admin-load-error").exists();
    assert.dom(".admin-history__empty").doesNotExist("not as if it were empty");

    stubVisits([visit("/admin/badges")]);
    await click(".admin-load-error button");

    assert.dom(".admin-feature-tile__title").hasText("/admin/badges");
  });

  test("keeps the history when clearing fails", async function (assert) {
    pretender.delete("/admin/features/history.json", () => response(500, {}));
    await render(<template><AdminHistoryPage /></template>);

    await click(".admin-history__clear");

    assert.dom(".admin-feature-tile__title").exists({ count: 2 });
  });
});
