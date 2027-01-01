import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import AiSpam from "discourse/plugins/discourse-ai/discourse/components/ai-spam";

const model = (overrides = {}) => ({
  is_enabled: true,
  available_llms: [],
  stats: {
    scanned_count: 40,
    spam_detected: 6,
    false_positives: 2,
    false_negatives: 1,
    daily_data: [],
  },
  ...overrides,
});

module("Integration | Component | AiSpam | stats", function (hooks) {
  setupRenderingTest(hooks);

  // parity: plugin-ai.spam.stats
  test("shows the last seven days' scan counts", async function (assert) {
    const spam = model();

    await render(<template><AiSpam @model={{spam}} /></template>);

    assert
      .dom(".ai-spam__stats .d-stat-tile")
      .exists({ count: 4 }, "scanned, detected, false positives, missed");
    assert.dom(".ai-spam__stats").includesText("40");
    assert.dom(".ai-spam__stats").includesText("6");
  });

  // parity: plugin-ai.spam.stats.review-links
  test("detected and false positive counts link to the review queue", async function (assert) {
    const spam = model({ flagging_username: "spam_bot", spam_score_type: 9 });

    await render(<template><AiSpam @model={{spam}} /></template>);

    assert
      .dom(".ai-spam__stats a[href*='flagged_by=spam_bot&status=all']")
      .exists();
    assert
      .dom(".ai-spam__stats a[href*='flagged_by=spam_bot&status=rejected']")
      .exists();
    assert.dom(".ai-spam__stats a[href*='ai_spam_false_negative']").exists();
  });

  test("leaves the counts to Spam's Overview in the new navigation", async function (assert) {
    this.owner.lookup("service:site-settings").admin_new_navigation = true;
    const spam = model();

    await render(<template><AiSpam @model={{spam}} /></template>);

    assert.dom(".ai-spam__stats").doesNotExist();
    assert.dom(".ai-spam").exists();
  });
});
