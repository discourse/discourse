import { fillIn, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import Form from "discourse/components/form";
import loadAccessibleName from "discourse/lib/load-accessible-name";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import formKit from "discourse/tests/helpers/form-kit-helper";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import DurationSelector from "discourse/plugins/discourse-ai/discourse/components/ai-quota-duration-selector";

const PRESET = ".duration-selector .d-select";

module("Integration | Component | AiQuotaDurationSelector", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.siteSettings.enable_new_select_controls = true;
  });

  test("picks a preset, or takes hours", async function (assert) {
    const accessibleName = await loadAccessibleName();
    let data = { duration: 86400 };
    const save = (saved) => (data = saved);

    await render(
      <template>
        <Form @data={{data}} @onSubmit={{save}} as |form|>
          <form.Field
            @name="duration"
            @title="Duration"
            @type="custom"
            as |field|
          >
            <field.Control>
              <DurationSelector
                @field={{field}}
                @onChange={{field.set}}
                @value={{field.value}}
              />
            </field.Control>
          </form.Field>
        </Form>
      </template>
    );

    assert.dSelect(PRESET).hasValue("86400");
    assert.true(
      accessibleName(document.querySelector(PRESET)).startsWith("Duration")
    );

    await dSelect(PRESET).select("3600");
    await formKit().submit();
    assert.strictEqual(data.duration, 3600);

    await dSelect(PRESET).select("custom");
    await fillIn(".duration-selector__hours-input", "5");
    await formKit().submit();
    assert.strictEqual(data.duration, 18000);
  });
});
