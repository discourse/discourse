import { getOwner } from "@ember/owner";
import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import selectKit from "discourse/tests/helpers/select-kit-helper";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import { i18n } from "discourse-i18n";
import AutomationField from "discourse/plugins/automation/admin/components/automation-field";
import AutomationFabricators from "discourse/plugins/automation/admin/lib/fabricators";

const CHOICES = ".control-group .d-select";

module("Integration | Component | DaChoicesField", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.automation = new AutomationFabricators(getOwner(this)).automation();
  });

  test("set value", async function (assert) {
    this.field = new AutomationFabricators(getOwner(this)).field({
      component: "choices",
      extra: { content: [{ name: "One", id: 1 }] },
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

    assert.strictEqual(this.field.metadata.value, 1);
  });

  test("empty multiselect", async function (assert) {
    this.field = new AutomationFabricators(getOwner(this)).field({
      component: "choices",
      extra: { multiselect: true, content: [{ name: "One", id: 1 }] },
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

    test("holds one choice, and can be emptied", async function (assert) {
      this.field = new AutomationFabricators(getOwner(this)).field({
        component: "choices",
        value: 1,
        extra: {
          content: [
            { name: "One", id: 1 },
            { name: "Two", translated_name: "Deux", id: 2 },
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

      assert.dSelect(CHOICES).hasLabel(i18n("One"));

      await dSelect(CHOICES).selectByName("Deux");
      assert.strictEqual(this.field.metadata.value, 2);

      await dSelect(CHOICES).clear();
      assert.strictEqual(this.field.metadata.value, null);
    });
    test("holds several choices, and nothing when the last is removed", async function (assert) {
      this.field = new AutomationFabricators(getOwner(this)).field({
        component: "choices",
        extra: {
          multiselect: true,
          content: [
            { name: "One", id: 1 },
            { name: "Two", id: 2 },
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

      await dSelect(CHOICES).select(1);
      await dSelect(CHOICES).select(2);
      assert.deepEqual(this.field.metadata.value, [1, 2]);

      await dSelect(CHOICES).remove(1);
      await dSelect(CHOICES).remove(2);
      assert.strictEqual(this.field.metadata.value, undefined);
    });
    test("a forced choice can't be changed", async function (assert) {
      this.field = new AutomationFabricators(getOwner(this)).field({
        component: "choices",
        value: 1,
        extra: { content: [{ name: "One", id: 1 }] },
      });
      this.field.isDisabled = true;

      await render(
        <template>
          <AutomationField
            @automation={{this.automation}}
            @field={{this.field}}
          />
        </template>
      );

      assert.dSelect(CHOICES).isDisabled();
    });
  });
});
