import { click, render, waitFor } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminFeatureDiscourseId from "discourse/admin/components/admin-feature-discourse-id";
import DialogHolder from "discourse/dialog-holder/components/dialog-holder";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";

module("Integration | Component | AdminFeatureDiscourseId", function (hooks) {
  setupRenderingTest(hooks);

  test("shows today's Discourse ID card in the tab", async function (assert) {
    pretender.get("/admin/config/login-and-authentication/discourse-id", () =>
      response({
        enabled: true,
        configured: true,
        stats: { total_users: 42, signups_30_days: 3, logins_30_days: 17 },
      })
    );

    await render(<template><AdminFeatureDiscourseId /></template>);
    await waitFor(".discourse-id-admin");

    assert.dom(".d-stat-tile__value").exists({ count: 3 }).hasText("42");
    assert.dom(".d-toggle-switch__checkbox").hasAria("checked", "true");
  });

  // parity: login.discourse-id.toggle
  // parity: login.discourse-id.regenerate
  test("the toggle saves, and regenerating credentials asks first", async function (assert) {
    const PATH = "/admin/config/login-and-authentication/discourse-id";
    pretender.get(PATH, () =>
      response({ enabled: false, configured: true, stats: {} })
    );
    pretender.put(`${PATH}/settings`, ({ requestBody }) => {
      assert.step(requestBody);
      return response({ success: "OK" });
    });
    pretender.post(`${PATH}/regenerate`, () => {
      assert.step("regenerate");
      return response({ success: "OK" });
    });

    await render(
      <template><AdminFeatureDiscourseId /><DialogHolder /></template>
    );
    await waitFor(".discourse-id-admin");
    await click(".d-toggle-switch__checkbox");
    assert.verifySteps(["enabled=true"]);

    await click(".discourse-id-admin__regenerate");
    assert.verifySteps([]);
    await click(".dialog-footer .btn-primary");
    assert.verifySteps(["regenerate"]);
  });

  // parity: login.discourse-id.regenerate.unconfigured
  test("regenerating is disabled until credentials exist", async function (assert) {
    pretender.get("/admin/config/login-and-authentication/discourse-id", () =>
      response({ enabled: false, configured: false, stats: {} })
    );

    await render(<template><AdminFeatureDiscourseId /></template>);
    await waitFor(".discourse-id-admin");

    assert.dom(".discourse-id-admin__regenerate").isDisabled();
  });

  // parity: login.discourse-id.refused
  test("a refused change says why and flips the toggle back", async function (assert) {
    const PATH = "/admin/config/login-and-authentication/discourse-id";
    const refuse = () => response(422, { errors: ["Not on this site"] });
    pretender.get(PATH, () =>
      response({ enabled: false, configured: true, stats: {} })
    );
    pretender.put(`${PATH}/settings`, refuse);
    pretender.post(`${PATH}/regenerate`, refuse);

    await render(
      <template><AdminFeatureDiscourseId /><DialogHolder /></template>
    );
    await waitFor(".discourse-id-admin");
    await click(".d-toggle-switch__checkbox");
    assert.dom(".dialog-body").includesText("Not on this site");
    await click(".dialog-footer .btn-primary");
    assert.dom(".d-toggle-switch__checkbox").hasAria("checked", "false");

    await click(".discourse-id-admin__regenerate");
    await click(".dialog-footer .btn-primary");
    assert.dom(".dialog-body").includesText("Not on this site");
    await click(".dialog-footer .btn-primary");
    assert.dom(".discourse-id-admin__regenerate").isEnabled();
  });
});
