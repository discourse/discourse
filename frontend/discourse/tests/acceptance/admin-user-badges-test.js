import { visit } from "@ember/test-helpers";
import { test } from "qunit";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

acceptance("Admin - Users Badges", function (needs) {
  needs.user();

  // parity: users.badges.list
  test("lists badges", async function (assert) {
    await visit("/admin/users/1/eviltrout/badges");

    assert.dom(`span[data-badge-name="Badge 8"]`).exists();
  });

  // parity: users.badges.back-to-user
  test("links back to the user", async function (assert) {
    await visit("/admin/users/1/eviltrout/badges");

    assert
      .dom(".admin-controls .nav-pills a")
      .hasAttribute("href", "/admin/users/1/eviltrout");
  });
});

acceptance("Admin - User TL3 requirements", function (needs) {
  needs.user();

  // parity: users.tl3-requirements.back-links
  test("links back to the user and to the members list", async function (assert) {
    await visit("/admin/users/1/eviltrout/tl3_requirements");

    assert
      .dom(".admin-controls .nav-pills li:nth-child(1) a")
      .hasAttribute("href", "/admin/users/1/eviltrout");
    assert
      .dom(".admin-controls .nav-pills li:nth-child(2) a")
      .hasAttribute("href", "/admin/users/list/member");
  });
});
