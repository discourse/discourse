import { visit } from "@ember/test-helpers";
import { test } from "qunit";
import { cloneJSON } from "discourse/lib/object";
import badgeFixtures from "discourse/tests/fixtures/badges-fixture";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

// Core's admin styles, and themes, are scoped to classes named after the
// page's route.
acceptance("Admin - page classes", function (needs) {
  needs.user({ admin: true });
  needs.pretender((server, helper) => {
    server.get("/admin/badges.json", () => {
      const json = cloneJSON(badgeFixtures["/admin/badges.json"]);
      json.admin_badges.triggers = { none: 0 };
      json.badge_types = [{ id: 3, name: "Bronze" }];
      json.badge_groupings = [{ id: 1, name: "Alpha", position: 10 }];
      return helper.response(json);
    });
    server.get("/admin/customize/email_style", () =>
      helper.response({
        email_style: {
          id: "email-style",
          html: "%{email_content}",
          css: "",
          default_html: "%{email_content}",
          default_css: "",
        },
      })
    );
  });

  // parity: extension-points.page-classes.list
  test("a list is inside its route's classes", async function (assert) {
    await visit("/admin/users/list/active");
    assert.dom(".admin-users.admin-users-list .users-list").exists();

    await visit("/admin/logs/search_logs");
    assert.dom(".admin-logs.admin-search-logs .search-logs-list").exists();
  });

  // parity: extension-points.page-classes.detail
  test("a record's page is inside its list's classes", async function (assert) {
    await visit("/admin/badges/2");
    assert.dom(".admin-badges .badges .current-badge").exists();

    await visit("/admin/users/1/eviltrout");
    assert.dom(".admin-users.admin-user .admin-user__details").exists();
  });

  // parity: extension-points.page-classes.editor
  test("the email style editor is inside its route's classes", async function (assert) {
    await visit("/admin/customize/email_style/css");
    assert
      .dom(".admin-customize.admin-customize-email-style .email-styles-editor")
      .exists();
  });
});
