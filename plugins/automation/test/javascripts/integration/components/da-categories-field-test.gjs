import { getOwner } from "@ember/owner";
import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import Category from "discourse/models/category";
import Site from "discourse/models/site";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import selectKit from "discourse/tests/helpers/select-kit-helper";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import AutomationField from "discourse/plugins/automation/admin/components/automation-field";
import AutomationFabricators from "discourse/plugins/automation/admin/lib/fabricators";

module("Integration | Component | DaCategoriesField", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.automation = new AutomationFabricators(getOwner(this)).automation();
  });

  test("sets values", async function (assert) {
    this.field = new AutomationFabricators(getOwner(this)).field({
      component: "categories",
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
    await selectKit().selectRowByValue(6);
    await selectKit().selectRowByValue(8);

    assert.deepEqual(this.field.metadata.value, [6, 8]);
  });

  test("empty", async function (assert) {
    this.field = new AutomationFabricators(getOwner(this)).field({
      component: "categories",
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
    await selectKit().selectRowByValue(6);

    assert.deepEqual(this.field.metadata.value, [6]);

    await selectKit().deselectItemByValue(6);

    assert.strictEqual(this.field.metadata.value, undefined);
  });

  test("with the new select controls, keeps a held category the site hasn't loaded", async function (assert) {
    this.siteSettings.enable_new_select_controls = true;
    const loaded = Category.findById(1);
    const remote = { id: 9990, name: "Remote held", slug: "remote-held" };
    Site.current().set("lazy_load_categories", true);
    Site.current().set("categories", [loaded]);
    Site.current().set("loadedCategoryIds", new Set([1]));
    pretender.get("/categories/find", (request) => {
      // Like the endpoint, it answers every category it was asked for.
      const asked = [request.queryParams.ids].flat().map(Number);
      return response({
        categories: [loaded, remote]
          .filter((category) => asked.includes(category.id))
          .map(({ id, name, slug }) => ({ id, name, slug })),
      });
    });
    this.field = new AutomationFabricators(getOwner(this)).field({
      component: "categories",
    });
    this.field.metadata.value = [1, remote.id];

    await render(
      <template>
        <AutomationField
          @automation={{this.automation}}
          @field={{this.field}}
        />
      </template>
    );

    assert.dSelect().hasChipNames([loaded.name, remote.name], "both are held");

    await dSelect().removeByName(loaded.name);

    assert.deepEqual(this.field.metadata.value, [remote.id]);
  });
});
