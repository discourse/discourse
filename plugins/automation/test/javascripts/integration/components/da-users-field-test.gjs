import { getOwner } from "@ember/owner";
import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import selectKit from "discourse/tests/helpers/select-kit-helper";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import AutomationField from "discourse/plugins/automation/admin/components/automation-field";
import AutomationFabricators from "discourse/plugins/automation/admin/lib/fabricators";

module("Integration | Component | DaUsersField", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.automation = new AutomationFabricators(getOwner(this)).automation();

    pretender.get("/u/search/users", () =>
      response({
        users: [
          {
            id: 7,
            username: "sam",
            avatar_template:
              "https://avatars.discourse.org/v3/letter/t/41988e/{size}.png",
          },
          {
            id: 8,
            username: "joffrey",
            avatar_template:
              "https://avatars.discourse.org/v3/letter/t/41988e/{size}.png",
          },
        ],
      })
    );
  });

  test("sets values", async function (assert) {
    this.field = new AutomationFabricators(getOwner(this)).field({
      component: "users",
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
    await selectKit().fillInFilter("sam");
    await selectKit().selectRowByValue("sam");
    await selectKit().fillInFilter("joffrey");
    await selectKit().selectRowByValue("joffrey");

    assert.deepEqual(this.field.metadata.value, ["sam", "joffrey"]);
  });

  test("allows emails", async function (assert) {
    this.field = new AutomationFabricators(getOwner(this)).field({
      component: "users",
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
    await selectKit().fillInFilter("j.jaffeux@example.com");
    await selectKit().selectRowByValue("j.jaffeux@example.com");

    assert.deepEqual(this.field.metadata.value, ["j.jaffeux@example.com"]);
  });

  test("empty", async function (assert) {
    this.field = new AutomationFabricators(getOwner(this)).field({
      component: "users",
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
    await selectKit().fillInFilter("sam");
    await selectKit().selectRowByValue("sam");

    assert.deepEqual(this.field.metadata.value, ["sam"]);

    await selectKit().deselectItemByValue("sam");

    assert.strictEqual(this.field.metadata.value, undefined);
  });

  module("with the new select controls", function (nestedHooks) {
    nestedHooks.beforeEach(function () {
      this.siteSettings.enable_new_select_controls = true;
    });

    test("sets values, addresses included", async function (assert) {
      this.field = new AutomationFabricators(getOwner(this)).field({
        component: "users",
      });
      this.field.metadata.value = undefined;

      await render(
        <template>
          <AutomationField
            @automation={{this.automation}}
            @field={{this.field}}
          />
        </template>
      );

      const users = dSelect(".users-field .d-select");
      await users.search("sam");
      await users.selectByName("sam");
      await users.search("someone@example.com");
      await users.select("someone@example.com");

      assert.deepEqual(this.field.metadata.value, [
        "sam",
        "someone@example.com",
      ]);
    });

    test("binds the picked accounts to their user ids", async function (assert) {
      this.field = new AutomationFabricators(getOwner(this)).field({
        component: "users",
      });
      this.field.metadata.value = undefined;

      await render(
        <template>
          <AutomationField
            @automation={{this.automation}}
            @field={{this.field}}
          />
        </template>
      );

      const users = dSelect(".users-field .d-select");
      await users.search("sam");
      await users.selectByName("sam");
      await users.search("someone@example.com");
      await users.select("someone@example.com");

      assert.deepEqual(this.field.metadata.selected_user_ids, [7, 0]);
      assert.deepEqual(this.field.metadata.user_ids, [7, 0]);
    });
  });
});
