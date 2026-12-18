import { click, currentURL, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import selectKit from "discourse/tests/helpers/select-kit-helper";

acceptance("Review | Settings", function (needs) {
  needs.user({ admin: true });

  let requestBody;
  needs.pretender((server, helper) => {
    server.put("/review/settings", (request) => {
      requestBody = decodeURIComponent(request.requestBody);
      return helper.response({});
    });
  });

  // parity: review.settings.nav-link
  test("the review nav links admins to Settings", async function (assert) {
    await visit("/review");
    await click(".reviewable-title a[href='/review/settings']");

    assert.strictEqual(currentURL(), "/review/settings");
  });

  // parity: review.settings.priorities
  test("saves the priority of each score type", async function (assert) {
    await visit("/review/settings");
    assert
      .dom(".reviewable-score-type:nth-of-type(1) .title")
      .hasText("Off-Topic");

    const priority = selectKit(
      ".reviewable-score-type:nth-of-type(1) .combo-box"
    );
    await priority.expand();
    await priority.selectRowByValue(10);
    await click(".save-settings");

    assert.dom(".reviewable-settings .saved").exists();
    assert.strictEqual(
      requestBody,
      "reviewable_priorities[3]=10&reviewable_priorities[4]=5"
    );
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
