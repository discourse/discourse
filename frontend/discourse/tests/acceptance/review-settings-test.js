import { click, triggerKeyEvent, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { parsePostData } from "discourse/tests/helpers/create-pretender";
import dSelect from "discourse/tests/helpers/d-select-helper";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

const OFF_TOPIC = ".reviewable-score-type[data-score-type-id='3'] .d-select";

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

  test("each flag type's priority is a static select named by the type", async function (assert) {
    await visit("/review/settings");

    assert.dom(OFF_TOPIC).hasAttribute("role", "combobox");
    assert.dom(OFF_TOPIC).doesNotHaveClass("--typeahead");
    const labelId = document
      .querySelector(OFF_TOPIC)
      .getAttribute("aria-labelledby");
    assert.dom(`#${labelId}`).hasText("Off-Topic");
    assert.dSelect(OFF_TOPIC).hasValue("0");

    await dSelect(OFF_TOPIC).open();
    assert
      .dom("[role='option'].--none")
      .doesNotExist("a priority can't be emptied");
    await dSelect(OFF_TOPIC).close();

    await triggerKeyEvent(OFF_TOPIC, "keydown", "Backspace");
    await triggerKeyEvent(OFF_TOPIC, "keydown", "Delete");
    assert.dSelect(OFF_TOPIC).hasValue("0", "keys don't empty it");
  });

  test("a picked priority is saved for its flag type", async function (assert) {
    await visit("/review/settings");
    await dSelect(OFF_TOPIC).select(10);
    await click(".save-settings");

    assert.deepEqual(savedBody.reviewable_priorities, { 3: "10", 4: "5" });
  });
});
