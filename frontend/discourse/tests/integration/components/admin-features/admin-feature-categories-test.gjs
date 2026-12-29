import { fillIn, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminFeatureCategories from "discourse/admin/components/admin-feature-categories";
import { withPluginApi } from "discourse/lib/plugin-api";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import { i18n } from "discourse-i18n";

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

    assert.dom(".admin-feature-category-list__type-filter").doesNotExist();
    assert.dom(".d-page-subheader__title").doesNotExist();
    assert.dom(".admin-feature-categories__new").exists();
    assert.deepEqual(this.requestedTypes, ["all"]);
  });

  test("a plugin can replace the new category button", async function (assert) {
    withPluginApi((api) =>
      api.renderInOutlet(
        "admin-category-management-create",
        <template>
          <@outletArgs.actions.Default
            class="upgrade"
            @translatedLabel="Upgrade"
          />
        </template>
      )
    );

    await render(<template><AdminFeatureCategories /></template>);

    assert.dom(".upgrade").hasText("Upgrade");
    assert.dom(".admin-feature-categories__new").doesNotExist();
  });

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
    assert
      .dom(".admin-feature-category-list__type-filter")
      .hasValue("support")
      .hasAria("label", i18n("admin.config.category_management.type_filter"));

    await fillIn(".admin-feature-category-list__type-filter", "all");

    assert.deepEqual(changes, [{ type: null }], "All is no filter");

    await fillIn(".admin-feature-category-list__type-filter", "support");

    assert.deepEqual(changes[1], { type: "support" });
  });

  test("the type filter with the new select controls", async function (assert) {
    this.owner.lookup("service:site-settings").enable_new_select_controls =
      true;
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
    assert
      .dSelect(".admin-feature-category-list__type-filter")
      .hasValue("support");

    await dSelect(".admin-feature-category-list__type-filter").select("all");

    assert.deepEqual(changes, [{ type: null }]);
  });

  test("an unknown type lists all categories", async function (assert) {
    this.owner.lookup("service:site").set("category_types", [SUPPORT]);
    const queryParams = { type: "gone" };

    await render(
      <template>
        <AdminFeatureCategories @queryParams={{queryParams}} />
      </template>
    );

    assert.dom(".admin-feature-category-list__type-filter").hasValue("all");
    assert.deepEqual(this.requestedTypes, ["all"]);
  });
});
