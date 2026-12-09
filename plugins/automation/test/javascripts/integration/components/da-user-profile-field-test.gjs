import { getOwner } from "@ember/owner";
import { click, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import AutomationField from "discourse/plugins/automation/admin/components/automation-field";
import AutomationFabricators from "discourse/plugins/automation/admin/lib/fabricators";

module("Integration | Component | DaUserProfileField", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.siteSettings.enable_new_select_controls = true;
    this.automation = new AutomationFabricators(getOwner(this)).automation();
  });

  test("offers the profile fields and takes typed ones", async function (assert) {
    this.field = new AutomationFabricators(getOwner(this)).field({
      component: "user_profile",
      value: ["website", "card_background"],
    });
    await render(
      <template>
        <AutomationField
          @automation={{this.automation}}
          @field={{this.field}}
        />
      </template>
    );

    const fields = ".group-field .d-select";
    assert
      .dom(
        `${fields} .d-select__chip[data-value='card_background'] .d-select__chip-label`
      )
      .hasText("card_background", "a typed value is its own name");

    await dSelect(fields).select("location");
    await dSelect(fields).search("dismissed_banner_key");
    await click("[role='option'].--create");

    assert.deepEqual(this.field.metadata.value, [
      "website",
      "card_background",
      "location",
      "dismissed_banner_key",
    ]);
  });
});
