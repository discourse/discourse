import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminCategoryManagementList from "discourse/admin/components/admin-category-management-list";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { i18n } from "discourse-i18n";

const IDEAS = {
  id: "ideas",
  name: "Ideas",
  description: "Collect feature ideas.",
  available: true,
};

const CATEGORY = {
  id: 7,
  slug: "feature-ideas",
  description_text: "Share what you'd like to see.",
  badge_chain: [],
  category_types: [{ id: "ideas", name: "Ideas" }],
  read_restricted: false,
  topic_count: 4,
};

module(
  "Integration | Component | AdminCategoryManagementList",
  function (hooks) {
    setupRenderingTest(hooks);

    hooks.beforeEach(function () {
      this.requests = [];
      pretender.get(
        "/admin/config/category-management/categories",
        (request) => {
          this.requests.push(request.queryParams);
          return response({
            categories: this.categories ?? [CATEGORY],
            has_more: false,
          });
        }
      );
    });

    // parity: category-management.type.scoped-list
    test("a type's page lists only that type's categories", async function (assert) {
      await render(
        <template>
          <AdminCategoryManagementList @categoryType={{IDEAS}} />
        </template>
      );

      assert.strictEqual(this.requests[0].type, "ideas");
      assert.dom(".d-page-subheader").includesText("Ideas");
      assert.dom(".d-page-subheader").includesText("Collect feature ideas.");
      assert.dom("tr[data-category-id='7']").exists();
      assert.dom(".admin-category-management-list__type-badge").doesNotExist();
    });

    // parity: category-management.type.all-shows-type-badges
    test("the All page tags each category with its types", async function (assert) {
      const all = { id: "all", name: "All categories", available: true };

      await render(
        <template>
          <AdminCategoryManagementList @categoryType={{all}} />
        </template>
      );

      assert.strictEqual(this.requests[0].type, "all");
      assert
        .dom(
          ".admin-category-management-list__type-badge[data-category-type='ideas']"
        )
        .hasText("Ideas");
    });

    // parity: category-management.type.empty
    test("names the type when it has no categories", async function (assert) {
      this.categories = [];

      await render(
        <template>
          <AdminCategoryManagementList @categoryType={{IDEAS}} />
        </template>
      );

      assert
        .dom(".admin-category-management-list__empty")
        .hasText(
          i18n("admin.config.category_management.no_results", { type: "Ideas" })
        );
    });

    // parity: category-management.type.unavailable
    test("an unavailable type says so instead of listing", async function (assert) {
      const unavailable = { ...IDEAS, available: false };

      await render(
        <template>
          <AdminCategoryManagementList @categoryType={{unavailable}} />
        </template>
      );

      assert.dom(".admin-category-management-list__unavailable").hasText(
        i18n("admin.config.category_management.types.unavailable", {
          categoryType: "Ideas",
        })
      );
      assert.dom(".admin-category-management-list__table").doesNotExist();
    });
  }
);
