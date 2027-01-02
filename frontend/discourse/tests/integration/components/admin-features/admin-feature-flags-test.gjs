import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminFeatureFlags from "discourse/admin/components/admin-feature-flags";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";

module("Integration | Component | AdminFeatureFlags", function (hooks) {
  setupRenderingTest(hooks);

  test("lists today's flags with an Add action", async function (assert) {
    await render(<template><AdminFeatureFlags /></template>);

    assert.dom(".admin-flag-item").exists();
    assert.dom(".admin-flags__header-add-flag").isEnabled();
  });

  test("disables Add at the custom flags limit", async function (assert) {
    this.siteSettings.custom_flags_limit = 0;

    await render(<template><AdminFeatureFlags /></template>);

    assert.dom(".admin-flags__header-add-flag").isDisabled();
  });
});
