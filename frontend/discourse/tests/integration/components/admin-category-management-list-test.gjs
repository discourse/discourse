import { trackedObject } from "@ember/reactive/collections";
import { click, fillIn, render, settled } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminCategoryManagementList from "discourse/admin/components/admin-category-management-list";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import stubIntersectionObserver from "discourse/tests/helpers/stub-intersection-observer";
import {
  disableLoadMoreObserver,
  enableLoadMoreObserver,
} from "discourse/ui-kit/d-load-more";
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
  badge_chain: [
    { id: 3, name: "Product", slug: "product", color: "0E76BD" },
    { id: 7, name: "Feature ideas", slug: "feature-ideas", color: "12A89D" },
  ],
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
            has_more: this.hasMore ?? false,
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
      assert.dom("tr[data-item-id='7']").exists();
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

    test("rows name the category, with its parents under it", async function (assert) {
      const all = { id: "all", name: "All categories", available: true };

      await render(
        <template>
          <AdminCategoryManagementList @categoryType={{all}} />
        </template>
      );

      assert.dom(".admin-list__name").hasText("Feature ideas");
      assert.dom(".admin-category-management-list__parents").hasText("Product");
      assert.dom(".admin-list__about").hasText("Share what you'd like to see.");
    });

    test("the uncategorized category has its name too", async function (assert) {
      const siteSettings = this.owner.lookup("service:site-settings");
      siteSettings.suppress_uncategorized_badge = true;
      this.owner.lookup("service:site").uncategorized_category_id = 7;

      await render(
        <template>
          <AdminCategoryManagementList @categoryType={{IDEAS}} />
        </template>
      );

      assert.dom(".admin-list__name").hasText("Feature ideas");
    });

    test("a type badge filters by its type", async function (assert) {
      const all = { id: "all", name: "All categories", available: true };
      const picked = [];
      const onChangeType = (id) => picked.push(id);

      await render(
        <template>
          <AdminCategoryManagementList
            @categoryType={{all}}
            @onChangeType={{onChangeType}}
          />
        </template>
      );
      await click(".admin-category-management-list__type-badge");

      assert.deepEqual(picked, ["ideas"]);
    });

    test("changing the type keeps the search", async function (assert) {
      const state = trackedObject({ type: IDEAS });

      await render(
        <template>
          <AdminCategoryManagementList @categoryType={{state.type}} />
        </template>
      );
      await fillIn(".d-filter-controls__input", "feature");
      state.type = { ...IDEAS, id: "support", name: "Support" };
      await settled();

      const { type, filter } = this.requests.at(-1);
      assert.deepEqual([type, filter], ["support", "feature"]);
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

    // parity: category-management.filters
    test("filters by text and visibility until the filters are reset", async function (assert) {
      const all = { id: "all", name: "All categories", available: true };

      await render(
        <template>
          <AdminCategoryManagementList @categoryType={{all}} />
        </template>
      );
      await fillIn(".d-filter-controls__input", "feature");
      await fillIn("select.d-filter-controls__dropdown", "restricted");

      assert.strictEqual(this.requests.at(-1).filter, "feature");
      assert.strictEqual(this.requests.at(-1).visibility, "restricted");

      await click(".d-filter-controls__reset");

      assert.false(Boolean(this.requests.at(-1).filter));
      assert.false(Boolean(this.requests.at(-1).visibility));
    });

    // parity: category-management.long-description
    test("cuts a long description short", async function (assert) {
      this.categories = [{ ...CATEGORY, description_text: "a".repeat(501) }];
      await render(
        <template>
          <AdminCategoryManagementList @categoryType={{IDEAS}} />
        </template>
      );

      assert.dom(".admin-list__about").hasText(`${"a".repeat(497)}...`);
    });

    // parity: category-management.load-more
    test("loads the next page on scroll", async function (assert) {
      enableLoadMoreObserver();
      const observations = stubIntersectionObserver();
      this.hasMore = true;

      try {
        await render(
          <template>
            <AdminCategoryManagementList @categoryType={{IDEAS}} />
          </template>
        );

        this.hasMore = false;
        this.categories = [{ ...CATEGORY, id: 8, slug: "older-ideas" }];
        await observations
          .findLast(({ element }) => element.matches(".load-more-sentinel"))
          .trigger();

        assert.strictEqual(this.requests.at(-1).page, "1");
        assert.dom("tr[data-item-id]").exists({ count: 2 });
      } finally {
        disableLoadMoreObserver();
      }
    });
  }
);
