import { click, fillIn, visit } from "@ember/test-helpers";
import { test } from "qunit";
import pretender, {
  parsePostData,
  response,
} from "discourse/tests/helpers/create-pretender";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import { i18n } from "discourse-i18n";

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

  // parity: users.badges.grant
  test("grants a badge with a reason", async function (assert) {
    pretender.get("/badges.json", () =>
      response({
        badges: [
          {
            id: 77,
            name: "Helper",
            badge_type_id: 1,
            enabled: true,
            manually_grantable: true,
          },
        ],
        badge_types: [{ id: 1, name: "Gold" }],
        badge_groupings: [],
      })
    );
    pretender.post("/user_badges", ({ requestBody }) => {
      const { username, reason } = parsePostData(requestBody);
      assert.step(`${username}: ${reason}`);
      return response({
        badges: [{ id: 77, name: "Helper", badge_type_id: 1 }],
        badge_types: [{ id: 1, name: "Gold" }],
        users: [{ id: 1, username: "eviltrout" }],
        user_badge: { id: 770, badge_id: 77, granted_by_id: 1 },
      });
    });

    await visit("/admin/users/1/eviltrout/badges");
    await fillIn(".user-badges form input", "/t/280");
    await click(".user-badges form .btn-primary");

    assert.verifySteps(["eviltrout: /t/280"]);
    assert.dom("#user-badges").includesText("Helper");
  });

  // parity: users.badges.revoke
  test("revokes a badge after a confirmation", async function (assert) {
    pretender.delete("/user_badges/:id", () => {
      assert.step("revoked");
      return response({});
    });

    await visit("/admin/users/1/eviltrout/badges");
    await click("#user-badges .btn-danger");
    assert.dom(".dialog-body").hasText(i18n("admin.badges.revoke_confirm"));
    assert.verifySteps([]);

    await click(".dialog-footer .btn-primary");
    assert.verifySteps(["revoked"]);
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
