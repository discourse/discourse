import { click, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminFeatureDebug from "discourse/admin/components/admin-feature-debug";
import { setPrefix } from "discourse/lib/get-url";
import { stubSiteSettings } from "discourse/tests/helpers/admin-ia-helpers";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";

module("Integration | Component | AdminFeatureDebug", function (hooks) {
  setupRenderingTest(hooks);

  // parity: logs.error-logs.link
  test("links each debugging tool", async function (assert) {
    setPrefix("/forum");
    await render(<template><AdminFeatureDebug /></template>);

    assert
      .dom(".admin-feature-debug__safe-mode a")
      .hasAttribute("href", "/forum/safe-mode");
    assert
      .dom(".admin-feature-debug__background-jobs a")
      .hasAttribute("href", "/forum/sidekiq");
    assert
      .dom(".admin-feature-debug__error-logs a")
      .hasAttribute("href", "/forum/logs");
  });

  test("switches enable_safe_mode with the shared feature switch", async function (assert) {
    this.owner.lookup("service:current-user").set("admin", true);
    stubSiteSettings([
      { setting: "enable_safe_mode", value: false, type: "bool" },
    ]);
    pretender.put("/admin/site_settings/enable_safe_mode", (request) => {
      assert.step(request.requestBody);
      return response({});
    });

    await render(<template><AdminFeatureDebug /></template>);
    await click(".admin-feature-debug__safe-mode .d-toggle-switch__checkbox");

    assert.verifySteps(["enable_safe_mode=true"]);
    assert
      .dom(".admin-feature-debug__safe-mode .admin-feature-toggle__state")
      .hasText("On");
  });
});
