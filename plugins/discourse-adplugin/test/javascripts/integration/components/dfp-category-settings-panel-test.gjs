import { trackedArray } from "@ember/reactive/collections";
import { click, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import DialogHolder from "discourse/dialog-holder/components/dialog-holder";
import Category from "discourse/models/category";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import DfpCategorySettingsPanel from "discourse/plugins/discourse-adplugin/admin/components/dfp-category-settings-panel";

module("Integration | Component | DfpCategorySettingsPanel", function (hooks) {
  setupRenderingTest(hooks);

  // parity: plugin-adplugin.dfp.list.renders-configured-categories-standard-table
  test("renders the configured categories as a standard admin table", async function (assert) {
    this.settings = [
      {
        id: 1,
        category_id: 3,
        category: Category.findById(3),
        gam_adunit: "/6355419/Travel",
        gam_keywords: "travel",
        gtm_taxonomy: "travel/europe",
      },
    ];

    await render(
      <template>
        <DfpCategorySettingsPanel @settings={{this.settings}} />
      </template>
    );

    assert
      .dom(".dfp-category-settings__row")
      .exists({ count: 1 }, "the saved configuration renders as a row");
    assert
      .dom(".dfp-category-settings__value")
      .includesText("/6355419/Travel", "the GAM ad unit is shown");
    assert
      .dom(".dfp-category-settings__edit")
      .exists("the row has a standard edit action");
    assert
      .dom(".dfp-category-settings__delete")
      .exists("the row has a standard delete action");
  });

  // parity: plugin-adplugin.dfp.list.renders-standard-createable-empty-state
  test("renders the standard createable empty state", async function (assert) {
    this.settings = [];

    await render(
      <template>
        <DfpCategorySettingsPanel @settings={{this.settings}} />
      </template>
    );

    assert
      .dom(".admin-config-area-empty-list")
      .exists("the standard admin empty state is shown");
    assert
      .dom(".admin-config-area-empty-list__cta-button")
      .hasText("Add category configuration", "the create action is clear");
  });

  // parity: plugin-adplugin.dfp.delete
  // parity: plugin-adplugin.dfp.delete.refused
  test("deletes a configuration after asking, or says why not", async function (assert) {
    const path = "/admin/plugins/pluginad/dfp_category_settings/1";
    this.settings = trackedArray([{ id: 1, category_id: 3 }]);
    await render(
      <template>
        <DfpCategorySettingsPanel @settings={{this.settings}} /><DialogHolder />
      </template>
    );

    pretender.delete(path, () => response(422, { errors: ["Still in use"] }));
    await click(".dfp-category-settings__delete");
    await click(".dialog-footer .btn-danger");

    assert.dom(".dialog-body").includesText("Still in use");
    assert.dom(".dfp-category-settings__row").exists();

    pretender.delete(path, () => response({}));
    await click(".dialog-footer .btn-primary");
    await click(".dfp-category-settings__delete");
    await click(".dialog-footer .btn-danger");

    assert.dom(".admin-config-area-empty-list").exists();
  });
});
