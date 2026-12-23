import { getOwner } from "@ember/owner";
import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import selectKit from "discourse/tests/helpers/select-kit-helper";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import AutomationField from "discourse/plugins/automation/admin/components/automation-field";
import AutomationFabricators from "discourse/plugins/automation/admin/lib/fabricators";

module("Integration | Component | DaTrustLevelsField", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.automation = new AutomationFabricators(getOwner(this)).automation();
  });

  test("set value", async function (assert) {
    this.field = new AutomationFabricators(getOwner(this)).field({
      component: "trust-levels",
    });

    await render(
      <template>
        <AutomationField
          @automation={{this.automation}}
          @field={{this.field}}
        />
      </template>
    );

    await selectKit().expand();
    await selectKit().selectRowByValue(1);
    await selectKit().selectRowByValue(2);

    assert.deepEqual(this.field.metadata.value, [1, 2]);
  });

  test("empty", async function (assert) {
    this.field = new AutomationFabricators(getOwner(this)).field({
      component: "trust-levels",
    });

    await render(
      <template>
        <AutomationField
          @automation={{this.automation}}
          @field={{this.field}}
        />
      </template>
    );
    await selectKit().expand();
    await selectKit().selectRowByValue(1);

    assert.deepEqual(this.field.metadata.value, [1]);

    await selectKit().deselectItemByValue(1);

    assert.strictEqual(this.field.metadata.value, undefined);
  });

  module("with the new select controls", function (nestedHooks) {
    nestedHooks.beforeEach(function () {
      this.siteSettings.enable_new_select_controls = true;
    });

    test("holds trust levels, and nothing when the last is removed", async function (assert) {
      this.field = new AutomationFabricators(getOwner(this)).field({
        component: "trust-levels",
      });
      await render(
        <template>
          <AutomationField
            @automation={{this.automation}}
            @field={{this.field}}
          />
        </template>
      );

      const levels = ".category-field .d-select";
      await dSelect(levels).select(1);
      await dSelect(levels).select(2);
      assert.deepEqual(this.field.metadata.value, [1, 2]);

      await dSelect(levels).remove(1);
      await dSelect(levels).remove(2);
      assert.strictEqual(this.field.metadata.value, undefined);
    });
  });
});
