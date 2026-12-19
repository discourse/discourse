import { module, test } from "qunit";
import {
  adminPageRoute,
  transitionToAdminPage,
} from "discourse/lib/admin-detail-routes";

module("Unit | Lib | admin-detail-routes", function () {
  test("keeps today's routes while the new navigation is off", function (assert) {
    const siteSettings = { admin_new_navigation: false };

    assert.deepEqual(
      adminPageRoute("adminCustomizeFormTemplates.edit", [3], siteSettings),
      { route: "adminCustomizeFormTemplates.edit", models: [3] }
    );
    assert.deepEqual(
      adminPageRoute("adminCustomizeFormTemplates.index", [], siteSettings),
      { route: "adminCustomizeFormTemplates.index", models: [] }
    );
  });

  test("links to the pages under the feature tab while it's on", function (assert) {
    const siteSettings = { admin_new_navigation: true };

    assert.deepEqual(
      adminPageRoute("adminCustomizeFormTemplates.edit", [3], siteSettings),
      { route: "adminFormTemplateEdit", models: [3] }
    );
    assert.deepEqual(
      adminPageRoute(
        "adminCustomizeFormTemplates.translations",
        [3],
        siteSettings
      ),
      { route: "adminFormTemplateTranslations", models: [3] }
    );
    assert.deepEqual(
      adminPageRoute("adminCustomizeFormTemplates.new", [], siteSettings),
      { route: "adminFormTemplateNew", models: [] }
    );
    assert.deepEqual(
      adminPageRoute("adminCustomizeFormTemplates.index", [], siteSettings),
      {
        route: "adminFeatures.item.tab",
        models: ["community", "composer", "form-templates"],
      },
      "the list is the feature tab"
    );
    assert.deepEqual(
      adminPageRoute("adminBadges.show", [1], siteSettings),
      { route: "adminBadges.show", models: [1] },
      "a page without one under a tab keeps today's route"
    );
  });

  test("transitions to the page for the navigation", function (assert) {
    const calls = [];
    const router = { transitionTo: (...args) => calls.push(args) };

    transitionToAdminPage(
      router,
      { admin_new_navigation: false },
      "adminCustomizeFormTemplates.edit",
      3
    );
    transitionToAdminPage(
      router,
      { admin_new_navigation: true },
      "adminCustomizeFormTemplates.edit",
      3
    );

    assert.deepEqual(calls, [
      ["adminCustomizeFormTemplates.edit", 3],
      ["adminFormTemplateEdit", 3],
    ]);
  });
});
