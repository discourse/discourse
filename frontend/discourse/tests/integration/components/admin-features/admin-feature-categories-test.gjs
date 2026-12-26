import { render, select } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminFeatureCategories from "discourse/admin/components/admin-feature-categories";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";

const SUPPORT = {
  id: "support",
  name: "Support",
  description: "Questions with accepted answers.",
  available: true,
};

module("Integration | Component | AdminFeatureCategories", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.requestedTypes = [];
    pretender.get(
      "/admin/config/category-management/categories",
      ({ queryParams }) => {
        this.requestedTypes.push(queryParams.type);
        return response({ categories: [], has_more: false });
      }
    );
  });

  test("lists all categories, with no type filter when there are no types", async function (assert) {
    this.owner.lookup("service:site").set("category_types", []);

    await render(<template><AdminFeatureCategories /></template>);

    assert.dom(".admin-category-management-list__type-filter").doesNotExist();
    assert.deepEqual(this.requestedTypes, ["all"]);
  });

  // parity: category-management.type.scoped-list
  test("lists the type in ?type=, and writes the picked type there", async function (assert) {
    this.owner.lookup("service:site").set("category_types", [SUPPORT]);
    const queryParams = { type: "support" };
    const changes = [];
    const onChange = (params) => changes.push(params);

    await render(
      <template>
        <AdminFeatureCategories
          @onChangeQueryParams={{onChange}}
          @queryParams={{queryParams}}
        />
      </template>
    );

    assert.deepEqual(this.requestedTypes, ["support"]);

    const type = ".admin-category-management-list__type-filter";
    assert.dom(type).hasValue("support");

    await select(type, "all");
    assert.deepEqual(changes, [{ type: null }], "All is no filter");
  });

  test("the type filter with the new select controls", async function (assert) {
    this.siteSettings.enable_new_select_controls = true;
    this.owner.lookup("service:site").set("category_types", [SUPPORT]);
    const queryParams = { type: "support" };
    const changes = [];
    const onChange = (params) => changes.push(params);

    await render(
      <template>
        <AdminFeatureCategories
          @onChangeQueryParams={{onChange}}
          @queryParams={{queryParams}}
        />
      </template>
    );

    const type = dSelect(".admin-category-management-list__type-filter");
    assert.dSelect(type).hasValue("support");

    await type.select("all");
    assert.deepEqual(changes, [{ type: null }], "All is no filter");
  });

  test("an unknown type lists all categories", async function (assert) {
    this.owner.lookup("service:site").set("category_types", [SUPPORT]);
    const queryParams = { type: "gone" };

    await render(
      <template>
        <AdminFeatureCategories @queryParams={{queryParams}} />
      </template>
    );

    assert.deepEqual(this.requestedTypes, ["all"]);
  });
});
