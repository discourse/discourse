import { getOwner } from "@ember/owner";
import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import dSelect from "discourse/tests/helpers/d-select-helper";
import AutomationField from "discourse/plugins/automation/admin/components/automation-field";
import AutomationFabricators from "discourse/plugins/automation/admin/lib/fabricators";

module("Integration | Component | DaPeriodField", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.siteSettings.enable_new_select_controls = true;
    this.automation = new AutomationFabricators(getOwner(this)).automation();
  });

  test("stores the picked frequency beside the interval", async function (assert) {
    this.field = new AutomationFabricators(getOwner(this)).field({
      component: "period",
      extra: {
        content: [
          {
            id: "hour",
            name: "discourse_automation.triggerables.recurring.frequencies.hour",
          },
          {
            id: "day",
            name: "discourse_automation.triggerables.recurring.frequencies.day",
          },
        ],
      },
    });
    await render(
      <template>
        <AutomationField
          @automation={{this.automation}}
          @field={{this.field}}
        />
      </template>
    );

    const frequency = ".period-field .d-select";
    assert.dSelect(frequency).hasNoSelection();

    await dSelect(frequency).select("day");

    assert.dSelect(frequency).hasValue("day");
    assert.deepEqual(
      { ...this.field.metadata.value },
      { interval: 1, frequency: "day" }
    );
  });
});
