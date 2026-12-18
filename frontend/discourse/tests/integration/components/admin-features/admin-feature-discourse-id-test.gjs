import { render, waitFor } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminFeatureDiscourseId from "discourse/admin/components/admin-feature-discourse-id";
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

    assert.dom(".discourse-id-stats__value").exists({ count: 3 }).hasText("42");
    assert.dom(".d-toggle-switch__checkbox").hasAria("checked", "true");
  });
});
