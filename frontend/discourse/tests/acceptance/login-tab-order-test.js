import { fillIn, findAll, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

acceptance("Login - tab order", function (needs) {
  needs.settings({
    enable_local_logins_via_code: true,
    enable_local_logins_via_email: true,
  });

  test("no control on the login page sets its own tab position", async function (assert) {
    await visit("/login");
    // A typed password shows the toggle that unmasks it.
    await fillIn("#login-account-password", "secret");

    const forced = findAll(".login-fullpage [tabindex]")
      .filter((element) => element.tabIndex > 0)
      .map((element) => element.id || element.className);

    assert.deepEqual(forced, [], "Tab follows the order of the page");
  });
});
