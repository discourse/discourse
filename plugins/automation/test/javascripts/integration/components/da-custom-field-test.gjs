import { getOwner } from "@ember/owner";
import { render, waitFor } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import dSelect from "discourse/tests/helpers/d-select-helper";
import selectKit from "discourse/tests/helpers/select-kit-helper";
import AutomationField from "discourse/plugins/automation/admin/components/automation-field";
import AutomationFabricators from "discourse/plugins/automation/admin/lib/fabricators";

module("Integration | Component | DaCustomField", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.automation = new AutomationFabricators(getOwner(this)).automation();

    pretender.get("/admin/config/user_fields", () => {
      return response({
        user_fields: [
          {
            id: 1,
            name: "Title",
            description: "your title",
            field_type: "text",
            editable: true,
            required: true,
            show_on_profile: true,
            show_on_user_card: true,
            searchable: true,
            position: 1,
          },
          {
            id: 2,
            name: "Favorite season",
            description: "your season",
            field_type: "text",
            editable: true,
            required: true,
            show_on_profile: true,
            show_on_user_card: true,
            searchable: true,
            position: 1,
          },
        ],
      });
    });
  });

  test("set value", async function (assert) {
    this.field = new AutomationFabricators(getOwner(this)).field({
      component: "custom_field",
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

  module("with the new select controls", function (nestedHooks) {
    nestedHooks.beforeEach(function () {
      this.siteSettings.enable_new_select_controls = true;
    });

    test("shows the held field by name and stores the picked one's id", async function (assert) {
      this.field = new AutomationFabricators(getOwner(this)).field({
        component: "custom_field",
        value: 1,
      });
      await render(
        <template>
          <AutomationField
            @automation={{this.automation}}
            @field={{this.field}}
          />
        </template>
      );

      const select = ".group-field .d-select";
      assert.dSelect(select).hasLabel("Title");

      await dSelect(select).select(2);
      assert.strictEqual(this.field.metadata.value, 2);
    });
    test("the held field isn't called unknown while the fields load", async function (assert) {
      const load = Promise.withResolvers();
      const store = getOwner(this).lookup("service:store");
      sinon.stub(store, "findAll").returns(load.promise);
      this.field = new AutomationFabricators(getOwner(this)).field({
        component: "custom_field",
        value: 1,
      });

      const rendered = render(
        <template>
          <AutomationField
            @automation={{this.automation}}
            @field={{this.field}}
          />
        </template>
      );
      const select = ".group-field .d-select";
      await waitFor(select);
      assert.dom(`${select} [role='combobox']`).hasNoValue();

      load.resolve({ content: [{ id: 1, name: "Title" }] });
      await rendered;

      assert.dSelect(select).hasLabel("Title");
    });

    test("several fields are stored by name", async function (assert) {
      this.field = new AutomationFabricators(getOwner(this)).field({
        component: "custom_fields",
        value: ["Favorite season"],
      });
      await render(
        <template>
          <AutomationField
            @automation={{this.automation}}
            @field={{this.field}}
          />
        </template>
      );

      const select = ".group-field .d-select";
      assert.dSelect(select).hasValue(["Favorite season"]);

      await dSelect(select).selectByName("Title");
      assert.deepEqual(this.field.metadata.value, ["Favorite season", "Title"]);
    });
  });
});
