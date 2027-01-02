import { click, currentURL, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { REVIEW_SETTINGS_TAB } from "discourse/routes/review/settings";
import { parsePostData } from "discourse/tests/helpers/create-pretender";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";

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

const OFF_TOPIC = ".reviewable-settings [data-name='3'] .d-select";

acceptance("Review settings with the new select controls", function (needs) {
  let savedBody;

  needs.user({ admin: true, moderator: true });
  needs.settings({ enable_new_select_controls: true });
  needs.hooks.beforeEach(() => (savedBody = null));
  needs.pretender((server, helper) => {
    server.get("/review/settings", () =>
      helper.response({
        reviewable_score_types: [
          { id: 3, title: "Off-Topic", reviewable_priority: 0 },
          { id: 4, title: "Inappropriate", reviewable_priority: 5 },
        ],
        reviewable_settings: {
          id: 13870,
          reviewable_score_type_ids: [3, 4],
          reviewable_priorities: [
            { id: 0, name: "Low" },
            { id: 5, name: "Medium" },
            { id: 10, name: "High" },
          ],
        },
        __rest_serializer: "1",
      })
    );
    server.put("/review/settings", (request) => {
      savedBody = parsePostData(request.requestBody);
      return helper.response({});
    });
  });

  test("each flag type's priority is a static select named by the type, and a picked priority is saved for its flag type", async function (assert) {
    await visit("/review/settings");

    assert.dom(OFF_TOPIC).doesNotHaveClass("--typeahead");
    assert.dSelect(OFF_TOPIC).hasValue("0");

    await dSelect(OFF_TOPIC).open();
    assert.dSelect(OFF_TOPIC).hasNoNoneOption("a priority can't be emptied");

    await dSelect(OFF_TOPIC).select(10);
    await click(".reviewable-settings .form-kit__button[type='submit']");

    assert.deepEqual(savedBody.reviewable_priorities, { 3: "10", 4: "5" });
  });
});
