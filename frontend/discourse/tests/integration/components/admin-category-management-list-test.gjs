import { tracked } from "@glimmer/tracking";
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

    // parity: category-management.filters
    test("filters by text and visibility until the filters are reset", async function (assert) {
      await render(
        <template>
          <AdminCategoryManagementList @categoryType={{IDEAS}} />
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

    // parity: category-management.type.switch
    test("switching to another type starts without filters", async function (assert) {
      const type = tracked(IDEAS);
      await render(
        <template>
          <AdminCategoryManagementList @categoryType={{type.value}} />
        </template>
      );
      await fillIn(".d-filter-controls__input", "feature");
      type.value = { ...IDEAS, id: "support", name: "Support" };
      await settled();

      assert.strictEqual(this.requests.at(-1).type, "support");
      assert.false(Boolean(this.requests.at(-1).filter));
    });

    // parity: category-management.long-description
    test("cuts a long description short", async function (assert) {
      this.categories = [{ ...CATEGORY, description_text: "a".repeat(501) }];
      await render(
        <template>
          <AdminCategoryManagementList @categoryType={{IDEAS}} />
        </template>
      );

      assert
        .dom("tr[data-category-id] .d-table__overview-about")
        .hasText(`${"a".repeat(497)}...`);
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
        assert.dom("tr[data-category-id]").exists({ count: 2 });
      } finally {
        disableLoadMoreObserver();
      }
    });
  }
);
