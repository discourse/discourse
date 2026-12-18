import { module, test } from "qunit";
import { hasPieChart } from "discourse/plugins/poll/lib/poll-settings";

module("Unit | Lib | poll-settings", function () {
  test("hasPieChart only draws a pie for regular and multiple polls", function (assert) {
    assert.true(
      hasPieChart({ type: "regular", chart_type: "pie" }),
      "a regular poll can be a pie"
    );
    assert.true(
      hasPieChart({ type: "multiple", chart_type: "pie" }),
      "a multiple choice poll can be a pie"
    );
    assert.false(
      hasPieChart({ type: "ranked_choice", chart_type: "pie" }),
      "a ranked choice poll is never a pie"
    );
    assert.false(
      hasPieChart({ type: "number", chart_type: "pie" }),
      "a number poll is never a pie"
    );
    assert.false(
      hasPieChart({ type: "regular", chart_type: "bar" }),
      "a bar chart is not a pie"
    );
  });
});
