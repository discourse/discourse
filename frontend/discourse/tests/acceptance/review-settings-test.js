import { click, currentURL, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { REVIEW_SETTINGS_TAB } from "discourse/routes/review/settings";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

acceptance("Review | Settings", function (needs) {
  needs.user({ admin: true });

  // parity: review.settings.nav-link
  test("the review nav links admins to Settings, in Moderation › Review", async function (assert) {
    await visit("/review");
    await click(".reviewable-title a[href='/review/settings']");

    assert.strictEqual(currentURL(), REVIEW_SETTINGS_TAB);
  });
});

acceptance("Review | Settings - moderator", function (needs) {
  needs.user({ admin: false, moderator: true });

  // parity: review.settings.nav-link
  test("the review nav has no Settings link for moderators", async function (assert) {
    await visit("/review");

    assert.dom(".reviewable-title a[href='/review/settings']").doesNotExist();
  });
});
