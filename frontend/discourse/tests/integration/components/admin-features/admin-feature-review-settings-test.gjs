import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminFeatureReviewSettings from "discourse/admin/components/admin-feature-review-settings";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";

module(
  "Integration | Component | AdminFeatureReviewSettings",
  function (hooks) {
    setupRenderingTest(hooks);

    test("loads today's review priorities", async function (assert) {
      pretender.get("/review/settings", () =>
        response({
          reviewable_score_types: [
            { id: 3, title: "Off-Topic", reviewable_priority: 0 },
          ],
          reviewable_settings: {
            id: 1,
            reviewable_score_type_ids: [3],
            reviewable_priorities: [{ id: 0, name: "Low" }],
          },
          __rest_serializer: "1",
        })
      );

      await render(<template><AdminFeatureReviewSettings /></template>);

      assert.dom(".reviewable-score-type .title").hasText("Off-Topic");
    });
  }
);
