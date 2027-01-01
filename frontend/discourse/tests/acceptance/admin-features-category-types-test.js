import { currentURL, fillIn, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

const SUPPORT = {
  id: "support",
  name: "Support",
  description: "Questions with accepted answers.",
  available: true,
};

function categoryTypes(needs, requestedTypes) {
  needs.site({ category_types: [SUPPORT] });
  needs.hooks.beforeEach(() => (requestedTypes.length = 0));
  needs.pretender((server, helper) => {
    server.get(
      "/admin/config/category-management/categories",
      ({ queryParams }) => {
        requestedTypes.push(queryParams.type);
        return helper.response({ categories: [], has_more: false });
      }
    );
    server.get("/admin/features/registry.json", () =>
      helper.response({
        adminFeatures: { redirects: [] },
        adminTabSettings: {},
      })
    );
  });
}

acceptance("Admin - category types, new navigation off", function (needs) {
  const requestedTypes = [];

  needs.user({ admin: true });
  categoryTypes(needs, requestedTypes);

  test("a category type's page is today's page", async function (assert) {
    await visit("/admin/config/category-management/support");

    assert.strictEqual(
      currentURL(),
      "/admin/config/category-management/support"
    );
    assert.dom(".admin-category-management-list").exists();
    assert.dom(".d-page-subheader").includesText("Support");
    assert.dom(".admin-feature-categories").doesNotExist();
    assert.deepEqual(requestedTypes, ["support"]);
  });
});

acceptance("Admin - category types, new navigation on", function (needs) {
  const requestedTypes = [];

  needs.user({ admin: true });
  needs.settings({ admin_new_navigation: true });
  categoryTypes(needs, requestedTypes);

  test("a category type's page is the Categories tab filtered to it", async function (assert) {
    await visit("/admin/config/category-management/support");

    assert.strictEqual(
      currentURL(),
      "/admin/features/spaces/discussion/categories?type=support"
    );
    assert
      .dom(
        ".admin-feature-tab[data-tab-id='categories'] .admin-feature-categories"
      )
      .exists();
    assert.dom(".admin-feature-tab__page").doesNotExist();
    assert.dom(".admin-feature-category-list__type-filter").hasValue("support");
    assert.deepEqual(requestedTypes, ["support"]);
    assert.dom(".admin-feature-categories__new").hasText("Add category");
  });

  test("picking a type keeps it in the tab's URL", async function (assert) {
    await visit("/admin/features/spaces/discussion/categories");

    assert.dom(".admin-feature-category-list__type-filter").hasValue("all");

    await fillIn(".admin-feature-category-list__type-filter", "support");

    assert.strictEqual(
      currentURL(),
      "/admin/features/spaces/discussion/categories?type=support"
    );
    assert.deepEqual(requestedTypes, ["all", "support"]);

    await fillIn(".admin-feature-category-list__type-filter", "all");

    assert.strictEqual(
      currentURL(),
      "/admin/features/spaces/discussion/categories",
      "All is no filter"
    );
  });
});
