import { click, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminFeatureReviewQueue from "discourse/admin/components/admin-feature-review-queue";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender from "discourse/tests/helpers/create-pretender";

module("Integration | Component | AdminFeatureReviewQueue", function (hooks) {
  setupRenderingTest(hooks);

  test("lists today's review queue and refreshes it in place", async function (assert) {
    pretender.handledRequest = (verb, path) => {
      if (["/review", "/review.json"].includes(path.split("?")[0])) {
        assert.step("load");
      }
    };

    await render(<template><AdminFeatureReviewQueue /></template>);
    assert.dom(".review-item").exists();

    await click(".refresh");
    assert.verifySteps(["load", "load"]);
  });
});
