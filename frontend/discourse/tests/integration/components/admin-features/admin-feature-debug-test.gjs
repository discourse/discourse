import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminFeatureDebug from "discourse/admin/components/admin-feature-debug";
import { setPrefix } from "discourse/lib/get-url";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";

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
});
