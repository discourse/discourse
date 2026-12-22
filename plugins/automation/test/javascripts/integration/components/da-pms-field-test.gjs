import { getOwner } from "@ember/owner";
import { click, fillIn, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import DialogHolder from "discourse/dialog-holder/components/dialog-holder";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import AutomationField from "discourse/plugins/automation/admin/components/automation-field";
import AutomationFabricators from "discourse/plugins/automation/admin/lib/fabricators";

module("Integration | Component | DaPmsField", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.automation = new AutomationFabricators(getOwner(this)).automation();
  });

  test("set value", async function (assert) {
    this.field = new AutomationFabricators(getOwner(this)).field({
      component: "pms",
    });

    await render(
      <template>
        <AutomationField
          @automation={{this.automation}}
          @field={{this.field}}
        />
      </template>
    );

    await click(".insert-pm");

    await fillIn(".pm-title", "title");
    await fillIn(".d-editor-input", "raw");
    await fillIn(".pm-delay", 6);

    assert.deepEqual(this.field.metadata.value, [
      {
        delay: "6",
        raw: "raw",
        title: "title",
      },
    ]);
  });

  // parity: plugin-automation.fields.pms.remove
  test("removes a personal message after asking", async function (assert) {
    this.field = new AutomationFabricators(getOwner(this)).field({
      component: "pms",
    });
    await render(
      <template>
        <AutomationField
          @automation={{this.automation}}
          @field={{this.field}}
        />
        <DialogHolder />
      </template>
    );
    await click(".insert-pm");
    await click(".btn-danger");
    assert.deepEqual(this.field.metadata.value.length, 1);

    await click(".dialog-footer .btn-primary");

    assert.dom(".pm-title").doesNotExist();
    assert.dom(".no-pm").exists();
  });
});
