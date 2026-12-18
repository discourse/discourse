import { click, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import ReviewableSettings from "discourse/components/reviewable/settings";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import selectKit from "discourse/tests/helpers/select-kit-helper";

module("Integration | Component | ReviewableSettings", function (hooks) {
  setupRenderingTest(hooks);

  test("saves the priority of each score type", async function (assert) {
    const settings = {
      reviewable_score_types: [
        { id: 3, title: "Off-Topic", reviewable_priority: 0 },
        { id: 4, title: "Inappropriate", reviewable_priority: 5 },
      ],
      reviewable_priorities: [
        { id: 0, name: "Low" },
        { id: 5, name: "Medium" },
        { id: 10, name: "High" },
      ],
    };
    pretender.put("/review/settings", ({ requestBody }) => {
      assert.step(decodeURIComponent(requestBody));
      return response({});
    });

    await render(
      <template><ReviewableSettings @settings={{settings}} /></template>
    );
    assert.dom(".reviewable-score-type .title").hasText("Off-Topic");

    const priority = selectKit(
      ".reviewable-score-type:nth-of-type(1) .combo-box"
    );
    await priority.expand();
    await priority.selectRowByValue(10);
    await click(".save-settings");

    assert.dom(".reviewable-settings .saved").exists();
    assert.verifySteps([
      "reviewable_priorities[3]=10&reviewable_priorities[4]=5",
    ]);
  });
});
