import { visit } from "@ember/test-helpers";
import { test } from "qunit";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

acceptance("Admin - Users Badges", function (needs) {
  needs.user();

  test("lists badges", async function (assert) {
    await visit("/admin/users/1/eviltrout/badges");

    assert.dom(`span[data-badge-name="Badge 8"]`).exists();
  });

  // parity: users.badges.back-to-user
  test("links back to the user", async function (assert) {
    await visit("/admin/users/1/eviltrout/badges");

    assert
      .dom(".back-button")
      .hasAttribute(
        "href",
        "/admin/features/members/users/all-users/1/eviltrout"
      )
      .hasText("eviltrout");
  });
});

acceptance("Admin - User TL3 requirements", function (needs) {
  needs.user();

  // parity: users.tl3-requirements.back-links
  test("links back to the user and to the members list", async function (assert) {
    await visit("/admin/users/1/eviltrout/tl3_requirements");

    assert
      .dom(".back-button")
      .hasAttribute(
        "href",
        "/admin/features/members/users/all-users/1/eviltrout"
      );
    assert
      .dom(".tl3-requirements__members")
      .hasAttribute("href", "/admin/users/list/member");
  });
});
