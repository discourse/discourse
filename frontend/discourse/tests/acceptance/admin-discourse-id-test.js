import { click, visit } from "@ember/test-helpers";
import { test } from "qunit";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

const PATH = "/admin/config/login-and-authentication/discourse-id";

acceptance("Admin - Login and authentication - Discourse ID", function (needs) {
  needs.user({ admin: true });

  function stubShow(attrs = {}) {
    pretender.get(PATH, () =>
      response({
        enabled: false,
        configured: true,
        stats: { total_users: 12, signups_30_days: 3, logins_30_days: 7 },
        ...attrs,
      })
    );
  }

  // parity: login.discourse-id.stats
  test("shows Discourse ID usage stats", async function (assert) {
    stubShow();
    await visit(PATH);

    assert.dom(".discourse-id-stats__value").exists({ count: 3 }).hasText("12");
    assert.dom(".discourse-id-stats__item:nth-child(2)").includesText("3");
    assert.dom(".discourse-id-stats__item:nth-child(3)").includesText("7");
  });

  // parity: login.discourse-id.toggle
  test("the toggle saves the enabled setting", async function (assert) {
    stubShow();
    pretender.put(`${PATH}/settings`, (request) => {
      assert.step(request.requestBody);
      return response({ success: "OK" });
    });

    await visit(PATH);
    await click(".discourse-id-header .d-toggle-switch__checkbox");

    assert.verifySteps(["enabled=true"]);
  });

  // parity: login.discourse-id.regenerate
  test("regenerating credentials asks for confirmation", async function (assert) {
    stubShow();
    pretender.post(`${PATH}/regenerate`, () => {
      assert.step("regenerate");
      return response({ success: "OK" });
    });

    await visit(PATH);
    await click(".discourse-id-footer .btn");
    await click(".dialog-footer .btn-primary");

    assert.verifySteps(["regenerate"]);
  });

  // parity: login.discourse-id.regenerate.unconfigured
  test("regenerating is disabled until credentials exist", async function (assert) {
    stubShow({ configured: false });
    await visit(PATH);

    assert.dom(".discourse-id-footer .btn").isDisabled();
  });

  // parity: login.discourse-id.refused
  test("a refused change says why and flips the toggle back", async function (assert) {
    stubShow();
    const refuse = () => response(422, { errors: ["Not on this site"] });
    pretender.put(`${PATH}/settings`, refuse);
    pretender.post(`${PATH}/regenerate`, refuse);
    const toggle = ".discourse-id-header .d-toggle-switch__checkbox";

    await visit(PATH);
    await click(toggle);
    assert.dom(".dialog-body").includesText("Not on this site");
    await click(".dialog-footer .btn-primary");
    assert.dom(toggle).hasAria("checked", "false");

    await click(".discourse-id-footer .btn");
    await click(".dialog-footer .btn-primary");
    assert.dom(".dialog-body").includesText("Not on this site");
    await click(".dialog-footer .btn-primary");
    assert.dom(".discourse-id-footer .btn").isEnabled();
  });
});
