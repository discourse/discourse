import { trackedObject } from "@ember/reactive/collections";
import { click, fillIn, render, settled } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminFeatureCategoryList from "discourse/admin/components/admin-feature-category-list";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { i18n } from "discourse-i18n";

const ALL = { id: "all", name: "All categories", available: true };
const IDEAS = { id: "ideas", name: "Ideas", available: true };

const CATEGORY = {
  id: 7,
  slug: "feature-ideas",
  description_text: "Share what you'd like to see.",
  badge_chain: [
    { id: 3, name: "Product", slug: "product", color: "0E76BD" },
    { id: 7, name: "Feature ideas", slug: "feature-ideas", color: "12A89D" },
  ],
  category_types: [{ id: "ideas", name: "Ideas" }],
  read_restricted: false,
  topic_count: 4,
};

module("Integration | Component | AdminFeatureCategoryList", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.categories = [CATEGORY];
    this.requests = [];
    pretender.get("/admin/config/category-management/categories", (request) => {
      this.requests.push(request.queryParams);
      return response({ categories: this.categories, has_more: false });
    });
  });

  test("rows name the category, with its parents under it", async function (assert) {
    await render(
      <template><AdminFeatureCategoryList @categoryType={{ALL}} /></template>
    );

    assert.dom("tr.admin-list__row[data-item-id='7']").exists();
    assert.dom(".admin-list__name").hasText("Feature ideas");
    assert.dom(".admin-feature-category-list__parents").hasText("Product");
    assert.dom(".admin-list__about").hasText("Share what you'd like to see.");
    assert.dom(".admin-list__link").hasAttribute("href", "/c/feature-ideas/7");
    assert
      .dom(".admin-feature-category-list__visibility")
      .includesText(i18n("admin.config.category_management.visibility.public"));
    assert.dom(".admin-feature-category-list__topic-count").includesText("4");
  });

  test("the uncategorized category has its name too", async function (assert) {
    this.owner.lookup("service:site-settings").suppress_uncategorized_badge =
      true;
    this.owner.lookup("service:site").uncategorized_category_id = 7;

    await render(
      <template><AdminFeatureCategoryList @categoryType={{ALL}} /></template>
    );

    assert.dom(".admin-list__name").hasText("Feature ideas");
  });

  test("a type badge filters by its type", async function (assert) {
    const picked = [];
    const onChangeType = (id) => picked.push(id);

    await render(
      <template>
        <AdminFeatureCategoryList
          @categoryType={{ALL}}
          @onChangeType={{onChangeType}}
        />
      </template>
    );
    await click(".admin-feature-category-list__type-badge");

    assert.deepEqual(picked, ["ideas"]);
  });

  test("a type's list leaves out the type badges", async function (assert) {
    await render(
      <template><AdminFeatureCategoryList @categoryType={{IDEAS}} /></template>
    );

    assert.strictEqual(this.requests[0].type, "ideas");
    assert.dom(".admin-list__row").exists({ count: 1 });
    assert.dom(".admin-feature-category-list__type-badge").doesNotExist();
  });

  test("changing the type keeps the search", async function (assert) {
    const state = trackedObject({ type: IDEAS });

    await render(
      <template>
        <AdminFeatureCategoryList @categoryType={{state.type}} />
      </template>
    );
    await fillIn(".d-filter-controls__input", "feature");
    state.type = { ...IDEAS, id: "support", name: "Support" };
    await settled();

    const { type, filter } = this.requests.at(-1);
    assert.deepEqual([type, filter], ["support", "feature"]);
  });

  test("resetting the filters lists every type again", async function (assert) {
    const picked = [];
    const onChangeType = (id) => picked.push(id);

    await render(
      <template>
        <AdminFeatureCategoryList
          @categoryType={{IDEAS}}
          @onChangeType={{onChangeType}}
        />
      </template>
    );
    await click(".d-filter-controls__reset");

    assert.deepEqual(picked, ["all"]);
  });

  test("says when there are no categories", async function (assert) {
    this.categories = [];
    const state = trackedObject({ type: ALL });

    await render(
      <template>
        <AdminFeatureCategoryList @categoryType={{state.type}} />
      </template>
    );

    const empty = ".admin-feature-category-list__empty";
    assert
      .dom(empty)
      .hasText(i18n("admin.config.category_management.no_categories"));

    state.type = IDEAS;
    await settled();

    assert
      .dom(empty)
      .hasText(
        i18n("admin.config.category_management.no_results", { type: "Ideas" })
      );
  });

  test("an unavailable type says so instead of listing", async function (assert) {
    const unavailable = { ...IDEAS, available: false };

    await render(
      <template>
        <AdminFeatureCategoryList @categoryType={{unavailable}} />
      </template>
    );

    assert.dom(".admin-feature-category-list__unavailable").hasText(
      i18n("admin.config.category_management.types.unavailable", {
        categoryType: "Ideas",
      })
    );
    assert.dom(".admin-list").doesNotExist();
  });
});
