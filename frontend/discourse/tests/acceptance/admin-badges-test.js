import { click, currentURL, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { cloneJSON } from "discourse/lib/object";
import badgeFixtures from "discourse/tests/fixtures/badges-fixture";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import formKit from "discourse/tests/helpers/form-kit-helper";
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

acceptance("Admin | Badges | form", function (needs) {
  let previews;
  let previewStatus;

  needs.user({ admin: true });
  needs.settings({ enable_badge_sql: true });
  needs.hooks.beforeEach(() => {
    previews = [];
    previewStatus = 200;
  });
  needs.pretender((server, helper) => {
    server.get("/admin/badges.json", () => {
      const json = cloneJSON(badgeFixtures["/admin/badges.json"]);
      json.admin_badges.triggers = { none: 0 };
      json.badge_types = [{ id: 3, name: "Bronze" }];
      json.badge_groupings = [{ id: 1, name: "Alpha", position: 10 }];
      Object.assign(json.badges[0], {
        query: "SELECT 1",
        trigger: 0,
        enabled: true,
        badge_type_id: 3,
        badge_grouping_id: 1,
      });
      return helper.response(json);
    });
    server.post("/admin/badges/preview.json", (request) => {
      previews.push(new URLSearchParams(request.requestBody));
      return helper.response(previewStatus, {
        grant_count: 1,
        sample: [{ username: "alice" }],
        query_plan: [{ "QUERY PLAN": "Seq Scan on users" }],
      });
    });
    server.delete("/admin/badges/:id", () => helper.response(500, {}));
  });

  async function openFirstBadge() {
    await visit("/admin/badges");
    await click(".admin-badge-list-item span[data-badge-name]");
  }

  // parity: badges.sql.preview.request
  test("previews the query, with its plan on request", async function (assert) {
    await openFirstBadge();
    await click(".preview-badge");

    assert.strictEqual(previews.at(-1).get("sql"), "SELECT 1");
    assert.strictEqual(previews.at(-1).get("explain"), "false");
    assert.dom(".badge-query-preview li").includesText("alice");

    await click(".badge-query-preview .modal-close");
    await click(".preview-badge-plan");

    assert.strictEqual(previews.at(-1).get("explain"), "true");
    assert
      .dom(".badge-query-preview .badge-query-plan")
      .hasText("Seq Scan on users");
  });

  // parity: badges.sql.preview.failed
  test("says when the preview failed", async function (assert) {
    previewStatus = 500;
    await openFirstBadge();
    await click(".preview-badge");

    assert.dom(".dialog-body").hasText("Network error");
    assert.dom(".badge-query-preview").doesNotExist();
  });

  // parity: badges.form.icon-or-image
  test("a badge needs an icon or an image", async function (assert) {
    await visit("/admin/badges/new");
    await click(".badge-form .form-kit__button[type=submit]");

    assert.form(".badge-form").hasErrors({
      icon: i18n("admin.badges.icon_or_image"),
      image: i18n("admin.badges.icon_or_image"),
    });
  });

  // parity: badges.new.discard
  test("deleting a badge that isn't saved yet returns to the list", async function (assert) {
    await visit("/admin/badges/new");
    await click(".badge-form__delete-badge-btn");

    assert.dom(".dialog-body").doesNotExist();
    assert.strictEqual(currentURL(), "/admin/badges");
  });

  // parity: badges.delete.failed
  test("says when a badge can't be deleted", async function (assert) {
    await openFirstBadge();
    const url = currentURL();
    await click(".badge-form__delete-badge-btn");
    await click(".dialog-footer .btn-danger");

    assert.dom(".dialog-body").hasText(i18n("generic_error"));
    assert.strictEqual(currentURL(), url);
  });

  // parity: badges.edit.refused
  test("a refused change says why and keeps it", async function (assert) {
    pretender.put("/admin/badges/:id", () =>
      response(422, { errors: ["Name has already been taken"] })
    );
    await openFirstBadge();
    await formKit().field("name").fillIn("Leader");
    await formKit().submit();

    assert.dom(".dialog-body").includesText("Name has already been taken");
    assert.form().field("name").hasValue("Leader");
  });
});
