import { click, currentURL, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { cloneJSON } from "discourse/lib/object";
import badgeFixtures from "discourse/tests/fixtures/badges-fixture";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import formKit from "discourse/tests/helpers/form-kit-helper";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import { i18n } from "discourse-i18n";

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
    await visit("/admin/badges/1");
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
    assert.strictEqual(currentURL(), "/admin/features/badges/badges");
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

    assert
      .dom(".badge-form .alert-error")
      .includesText("Name has already been taken");
    assert.form().field("name").hasValue("Leader");
  });
});
