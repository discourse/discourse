import { click, fillIn, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminHistoryPage from "discourse/admin/templates/admin-history";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { i18n } from "discourse-i18n";

const DAY = 24 * 60 * 60 * 1000;

const visit = (url, { key = "items.badges", daysAgo = 0 } = {}) => ({
  url,
  i18n_key: `admin.new_navigation.registry.${key}.name`,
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
      visit("/admin/features/appearance", { key: "sections.appearance" }),
      visit("/admin/users/list/active", { key: "tabs.users.all_users" }),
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
    assert.dom(".admin-feature-tile__title").hasText("Badges");
    assert.dom(".admin-feature-tile__meta").includesText("3 visits");
  });

  test("uses the current translation of the latest key and skips missing entries", async function (assert) {
    stubVisits([
      visit("/admin/badges/1", { key: "items.users", daysAgo: 2 }),
      visit("/admin/badges/1"),
      visit("/admin/removed", { key: "items.removed_plugin" }),
    ]);
    await render(<template><AdminHistoryPage /></template>);

    assert
      .dom(".admin-feature-tile__title")
      .exists({ count: 1 }, "removed keys are hidden");
    assert
      .dom(".admin-feature-tile__title")
      .hasText("Badges", "the latest name is used");
    await fillIn(".d-filter-controls__input", "badges");
    assert
      .dom(".admin-feature-tile__meta")
      .includesText("2 visits", "both visits count");

    await fillIn(".d-filter-controls__input", "users");
    assert
      .dom(".admin-feature-tile")
      .doesNotExist("the previous label no longer matches");
  });

  test("says when it can't load, and tries again", async function (assert) {
    pretender.get("/admin/features/history.json", () => response(500, {}));
    await render(<template><AdminHistoryPage /></template>);

    assert.dom(".admin-load-error").exists();
    assert.dom(".admin-history__empty").doesNotExist("not as if it were empty");

    stubVisits([visit("/admin/badges")]);
    await click(".admin-load-error button");

    assert.dom(".admin-feature-tile__title").hasText("Badges");
  });

  test("keeps the history when clearing fails", async function (assert) {
    pretender.delete("/admin/features/history.json", () => response(500, {}));
    await render(<template><AdminHistoryPage /></template>);

    await click(".admin-history__clear");

    assert.dom(".admin-feature-tile__title").exists({ count: 2 });
  });
});
