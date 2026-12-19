import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import ReviewableSettings from "discourse/components/reviewable/settings";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import formKit from "discourse/tests/helpers/form-kit-helper";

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
    assert.form().field("3").hasTitle("Off-Topic");

    await formKit().field("3").select(10);
    await formKit().submit();

    assert.verifySteps([
      "reviewable_priorities[3]=10&reviewable_priorities[4]=5",
    ]);
  });
});
