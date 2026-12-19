import { fillIn, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminFeatureCategories from "discourse/admin/components/admin-feature-categories";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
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

    assert.dom(".admin-feature-categories__type").doesNotExist();
    assert
      .dom(".d-page-subheader__title")
      .hasText(i18n("admin.config.category_management.types.all.title"));
    assert.deepEqual(this.requestedTypes, ["all"]);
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

    assert.dom(".d-page-subheader__title").hasText("Support");
    assert.deepEqual(this.requestedTypes, ["support"]);
    assert
      .dom(".admin-feature-categories__type")
      .hasValue("support")
      .hasAria("label", i18n("admin.config.category_management.type_filter"));

    await fillIn(".admin-feature-categories__type", "all");

    assert.deepEqual(changes, [{ type: null }], "All is no filter");

    await fillIn(".admin-feature-categories__type", "support");

    assert.deepEqual(changes[1], { type: "support" });
  });

  test("an unknown type lists all categories", async function (assert) {
    this.owner.lookup("service:site").set("category_types", [SUPPORT]);
    const queryParams = { type: "gone" };

    await render(
      <template>
        <AdminFeatureCategories @queryParams={{queryParams}} />
      </template>
    );

    assert.dom(".admin-feature-categories__type").hasValue("all");
    assert.deepEqual(this.requestedTypes, ["all"]);
  });
});
