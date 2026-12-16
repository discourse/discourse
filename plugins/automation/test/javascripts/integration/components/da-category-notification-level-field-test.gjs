import { getOwner } from "@ember/owner";
import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import notificationsTracking from "discourse/tests/helpers/notifications-tracking-helper";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import AutomationField from "discourse/plugins/automation/admin/components/automation-field";
import AutomationFabricators from "discourse/plugins/automation/admin/lib/fabricators";

module(
  "Integration | Component | DaCategoryNotificationLevelField",
  function (hooks) {
    setupRenderingTest(hooks);

    hooks.beforeEach(function () {
      this.automation = new AutomationFabricators(getOwner(this)).automation();
    });

    test("set value", async function (assert) {
      this.field = new AutomationFabricators(getOwner(this)).field({
        component: "category_notification_level",
      });

      await render(
        <template>
          <AutomationField
            @automation={{this.automation}}
            @field={{this.field}}
          />
        </template>
      );
      await notificationsTracking().selectLevelId(2);

      assert.strictEqual(this.field.metadata.value, 2);
    });

    test("set value with the new select controls", async function (assert) {
      this.siteSettings.enable_new_select_controls = true;
      this.field = new AutomationFabricators(getOwner(this)).field({
        component: "category_notification_level",
      });

      await render(
        <template>
          <AutomationField
            @automation={{this.automation}}
            @field={{this.field}}
          />
        </template>
      );

      assert
        .dom(dSelect().combobox())
        .hasAria("label", /^(?!Notification level)/, "is named by its field");

      await notificationsTracking().selectLevelId(1);

      assert.strictEqual(
        this.field.metadata.value,
        1,
        "the normal level can be picked while nothing is set"
      );
    });
  }
);
