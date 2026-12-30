import { render, waitFor } from "@ember/test-helpers";
import { module, test } from "qunit";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { i18n } from "discourse-i18n";
import AiReviewRescanBanner from "discourse/plugins/discourse-ai/discourse/components/ai-review-rescan-banner";

module("Integration | Component | AiReviewRescanBanner", function (hooks) {
  setupRenderingTest(hooks);

  test("shows how far a running re-scan has got", async function (assert) {
    pretender.get("/review/bulk/summary.json", () =>
      response({
        rescanning_unavailable: true,
        rescanned: 1200,
        rescan_total: 7403,
      })
    );
    const noop = () => {};

    await render(
      <template><AiReviewRescanBanner @onComplete={{noop}} /></template>
    );
    await waitFor(".ai-review-rescan__progress");

    assert.dom(".ai-review-rescan__message").includesText(
      i18n("discourse_ai.review_bulk.rescan.running_progress", {
        done: "1,200",
        total: "7,403",
      })
    );
    assert
      .dom(".ai-review-rescan__progress")
      .hasAttribute("max", "7403")
      .hasAttribute("value", "1200");
  });
});
