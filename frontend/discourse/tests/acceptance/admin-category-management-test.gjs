import { click, currentURL, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { withPluginApi } from "discourse/lib/plugin-api";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import { i18n } from "discourse-i18n";

acceptance("Admin - Category management", function (needs) {
  needs.user({ admin: true, can_create_category: true });
  needs.site({
    category_types: [
      {
        id: "ideas",
        name: "Ideas",
        title: "Ideas",
        description: "Collect feature ideas.",
        available: true,
        visible: true,
      },
    ],
  });
  needs.pretender((server, helper) => {
    server.get("/admin/config/category-management/categories", () =>
      helper.response({ categories: [], has_more: false })
    );
    server.get("/categories/types", () =>
      helper.response({
        types: ["discussion", "ideas"].map((id) => ({
          id,
          name: id,
          title: id,
          svg_icon: "comments",
          configuration_schema: {},
          available: true,
        })),
        counts: { discussion: 1, ideas: 0 },
        name_conflicts: {},
      })
    );
  });

  // parity: category-management.index-redirect
  // parity: category-management.tabs
  test("opens on All categories, with a tab per category type", async function (assert) {
    await visit("/admin/config/category-management");

    assert.strictEqual(currentURL(), "/admin/config/category-management/all");
    assert
      .dom(".d-nav-submenu__tabs a")
      .exists({ count: 3 }, "Settings, All categories and one per type");
    assert
      .dom(".d-nav-submenu__tabs a.active")
      .hasText(i18n("admin.config.category_management.types.all.title"));
    assert
      .dom(
        ".d-nav-submenu__tabs a[href='/admin/config/category-management/ideas']"
      )
      .hasText("Ideas");
  });

  // parity: category-management.type.by-url
  test("a category type's page can be opened by its URL", async function (assert) {
    pretender.get("/admin/config/category-management/categories", (request) => {
      assert.step(request.queryParams.type);
      return response({ categories: [], has_more: false });
    });

    await visit("/admin/config/category-management/ideas");

    assert.verifySteps(["ideas"]);
    assert.dom(".d-nav-submenu__tabs a.active").hasText("Ideas");
  });

  // parity: category-management.create-category
  test("Create category starts the new category flow", async function (assert) {
    await visit("/admin/config/category-management/all");
    await click(".d-page-header__actions .btn-primary");

    assert.strictEqual(currentURL(), "/new-category/setup");
  });

  // parity: category-management.create-category.plugin-outlet
  test("a plugin can replace Create category", async function (assert) {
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

    await visit("/admin/config/category-management/all");

    assert.dom(".d-page-header__actions .upgrade").hasText("Upgrade");
    assert.dom(".d-page-header__actions .btn-primary").doesNotExist();
  });
});
