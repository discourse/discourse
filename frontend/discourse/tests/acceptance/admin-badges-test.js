import { click, currentURL, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { cloneJSON } from "discourse/lib/object";
import badgeFixtures from "discourse/tests/fixtures/badges-fixture";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import { i18n } from "discourse-i18n";

acceptance("Admin | Badges", function (needs) {
  let savedGroupings;

  needs.user({ admin: true });
  needs.hooks.beforeEach(() => (savedGroupings = null));
  needs.pretender((server, helper) => {
    server.get("/admin/badges.json", () => {
      const json = cloneJSON(badgeFixtures["/admin/badges.json"]);
      json.admin_badges.triggers = { none: 0 };
      json.badge_types = [{ id: 3, name: "Bronze" }];
      json.badge_groupings = [
        { id: 1, name: "Alpha", position: 10 },
        { id: 2, name: "Beta", position: 11 },
      ];
      return helper.response(json);
    });
    server.post("/admin/badges/badge_groupings", (request) => {
      savedGroupings = new URLSearchParams(request.requestBody);
      return helper.response({
        badge_groupings: [
          { id: 2, name: "Beta", position: 0 },
          { id: 1, name: "Alpha", position: 1 },
        ],
      });
    });
  });

  // parity: badges.header
  test("has New badge, Award badge and Group settings actions and two tabs", async function (assert) {
    await visit("/admin/badges");

    assert
      .dom(".d-page-header__title")
      .hasText(i18n("admin.config.badges.title"));
    assert.dom(".edit-groupings-btn").exists();
    assert
      .dom(".admin-badges-tabs__settings a")
      .hasAttribute("href", "/admin/badges/settings");
    assert
      .dom(".admin-badges-tabs__index a")
      .hasAttribute("href", "/admin/badges");

    assert.dom(".new-badge").hasText(i18n("admin.badges.new"));

    await click(".award-badge");
    assert.strictEqual(currentURL(), "/admin/badges/award/new");
  });

  // parity: badges.list
  test("lists every badge, each linking to its own page", async function (assert) {
    await visit("/admin/badges");

    assert.dom(".admin-badge-list-item").exists({ count: 3 });

    await click('.admin-badge-list-item span[data-badge-name="Only image"]');

    assert.strictEqual(currentURL(), "/admin/badges/2");
    assert.dom(".admin-badges-tabs__index a").hasClass("active");
  });

  // parity: badges.groupings.reorder
  test("Group settings reorders groupings and saves them in the new order", async function (assert) {
    await visit("/admin/badges");
    await click(".edit-groupings-btn");

    assert.dom(".badge-groupings-modal").exists();
    assert
      .dom(".badge-grouping-item:first-child .badge-grouping")
      .hasText("Alpha");

    await click(".badge-grouping-item:first-child .d-icon-chevron-down");
    await click(".badge-groupings__save");

    assert.deepEqual(savedGroupings.getAll("ids[]"), ["2", "1"]);
    assert.deepEqual(savedGroupings.getAll("names[]"), ["Beta", "Alpha"]);
    assert.dom(".badge-groupings-modal").doesNotExist();
  });
});
