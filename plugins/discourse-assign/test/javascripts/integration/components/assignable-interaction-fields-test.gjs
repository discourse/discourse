import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import dSelect from "discourse/tests/helpers/d-select-helper";
import AssignableInteractionFields from "discourse/plugins/discourse-assign/discourse/connectors/groups-interaction-custom-options/assignable-interaction-fields";

module(
  "Integration | Component | AssignableInteractionFields",
  function (hooks) {
    setupRenderingTest(hooks);

    test("holds who can assign the group", async function (assert) {
      this.siteSettings.enable_new_select_controls = true;
      const model = this.owner
        .lookup("service:store")
        .createRecord("group", { name: "goths" });
      const outletArgs = { model };
      const level = ".groups-form-assignable-level";

      await render(
        <template>
          <AssignableInteractionFields @outletArgs={{outletArgs}} />
        </template>
      );

      assert.dom(level).hasText("Nobody");

      await dSelect(level).select(99);

      assert.strictEqual(model.assignable_level, 99);
      assert.dom(level).hasText("Everyone");
    });
  }
);
