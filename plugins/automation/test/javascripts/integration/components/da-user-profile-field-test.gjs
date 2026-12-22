import { getOwner } from "@ember/owner";
import { render } from "@ember/test-helpers";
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

    const fields = dSelect(".group-field .d-select");
    assert.strictEqual(
      fields.chips().find((chip) => chip.value === "card_background")?.label,
      "card_background",
      "a typed value is its own name"
    );

    await fields.select("location");
    await fields.selectCreate("dismissed_banner_key");

    assert.deepEqual(this.field.metadata.value, [
      "website",
      "card_background",
      "location",
      "dismissed_banner_key",
    ]);
  });
});
