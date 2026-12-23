import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminFeatureBadges from "discourse/admin/components/admin-feature-badges";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";

module("Integration | Component | AdminFeatureBadges", function (hooks) {
  setupRenderingTest(hooks);

  test("says so when the badges can't load", async function (assert) {
    pretender.get("/admin/badges.json", () => response(500, {}));
    await render(<template><AdminFeatureBadges /></template>);

    assert.dom(".admin-load-error").exists();
  });
});
