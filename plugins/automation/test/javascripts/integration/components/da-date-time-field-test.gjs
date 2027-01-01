import { getOwner } from "@ember/owner";
import { click, fillIn, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import AutomationField from "discourse/plugins/automation/admin/components/automation-field";
import AutomationFabricators from "discourse/plugins/automation/admin/lib/fabricators";

module("Integration | Component | DaDateTimeField", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.automation = new AutomationFabricators(getOwner(this)).automation();
  });

  test("set value", async function (assert) {
    this.field = new AutomationFabricators(getOwner(this)).field({
      component: "date_time",
    });

    await render(
      <template>
        <AutomationField
          @automation={{this.automation}}
          @field={{this.field}}
        />
      </template>
    );
    await fillIn("input", "2023-10-03T12:34");

    assert.notStrictEqual(this.field.metadata.value, null);
  });

  // parity: plugin-automation.fields.date-time.reset
  test("clears the date", async function (assert) {
    this.field = new AutomationFabricators(getOwner(this)).field({
      component: "date_time",
    });
    await render(
      <template>
        <AutomationField
          @automation={{this.automation}}
          @field={{this.field}}
        />
      </template>
    );
    await fillIn("input", "2023-10-03T12:34");
    await click("button");

    assert.dom("input").hasValue("");
    assert.strictEqual(this.field.metadata.value, null);
  });
});
