import { getOwner } from "@ember/owner";
import { click, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import dSelect from "discourse/tests/helpers/d-select-helper";
import selectKit from "discourse/tests/helpers/select-kit-helper";
import { i18n } from "discourse-i18n";
import AutomationField from "discourse/plugins/automation/admin/components/automation-field";
import AutomationFabricators from "discourse/plugins/automation/admin/lib/fabricators";

module("Integration | Component | DaTextListField", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.automation = new AutomationFabricators(getOwner(this)).automation();
  });

  test("set value", async function (assert) {
    this.field = new AutomationFabricators(getOwner(this)).field({
      component: "text_list",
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
    await selectKit().fillInFilter("test");
    await selectKit().selectRowByValue("test");

    assert.deepEqual(this.field.metadata.value, ["test"]);
  });

  module("with the new select controls", function (nestedHooks) {
    nestedHooks.beforeEach(function () {
      this.siteSettings.enable_new_select_controls = true;
    });

    test("adds typed values and removes them", async function (assert) {
      this.field = new AutomationFabricators(getOwner(this)).field({
        component: "text_list",
        value: ["candles"],
      });
      await render(
        <template>
          <AutomationField
            @automation={{this.automation}}
            @field={{this.field}}
          />
        </template>
      );

      const list = ".text-list-field .d-select";
      assert
        .dom(
          `${list} .d-select__chip[data-value='candles'] .d-select__chip-label`
        )
        .hasText("candles");

      await dSelect(list).search(" velvet ");
      await click("[role='option'].--create");
      assert.deepEqual(this.field.metadata.value, ["candles", "velvet"]);

      await dSelect(list).remove("candles");
      assert.deepEqual(this.field.metadata.value, ["velvet"]);
    });
    test("an empty list asks for a value", async function (assert) {
      this.field = new AutomationFabricators(getOwner(this)).field({
        component: "text_list",
      });
      await render(
        <template>
          <AutomationField
            @automation={{this.automation}}
            @field={{this.field}}
          />
        </template>
      );

      const list = ".text-list-field .d-select";
      assert
        .dom(`${list} [role='combobox']`)
        .hasAttribute(
          "placeholder",
          i18n("discourse_automation.fields.text_list.placeholder")
        );

      await dSelect(list).open();
      assert
        .dom(".d-select__panel")
        .includesText(i18n("discourse_automation.fields.text_list.empty"));
    });
  });
});
