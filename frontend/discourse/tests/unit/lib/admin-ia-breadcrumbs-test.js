import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import { featureBreadcrumbs } from "discourse/admin/lib/admin-ia-breadcrumbs";
import {
  findAdminIaFeature,
  findAdminIaPage,
} from "discourse/admin/lib/admin-ia-registry";
import {
  addAdminFeature,
  addAdminSection,
} from "discourse/tests/helpers/admin-ia-helpers";

const admin = { admin: true };
const paths = (itemId) => {
  const { section, item } = findAdminIaFeature(itemId);
  return featureBreadcrumbs(section, item, admin).map((crumb) => crumb.path);
};

module("Unit | Lib | admin-ia-breadcrumbs", function (hooks) {
  setupTest(hooks);

  test("a feature follows the page the sidebar links to, not its part of it", function (assert) {
    assert.deepEqual(paths("composer"), [
      "/admin/features/members",
      "/admin/features/composer",
    ]);
    assert.deepEqual(paths("logo"), [
      "/admin/features/appearance",
      "/admin/features/logo",
    ]);
  });

  test("a part's own page follows the page it's part of", function (assert) {
    const crumbs = (id) =>
      featureBreadcrumbs(findAdminIaPage(id), null, admin).map(
        (crumb) => crumb.label
      );

    assert.deepEqual(crumbs("branding"), ["Appearance", "Branding"]);
    assert.deepEqual(crumbs("appearance"), ["Appearance"]);
  });

  test("Security sits under Advanced, where its card is", function (assert) {
    assert.deepEqual(paths("security"), [
      "/admin/features/advanced",
      "/admin/features/security",
    ]);
  });

  test("a feature on a page of cards sits under that page", function (assert) {
    assert.deepEqual(paths("about-your-site"), [
      "/admin/features/site",
      "/admin/features/about-your-site",
    ]);
  });

  test("a feature that is its own place in the sidebar stands alone", function (assert) {
    addAdminSection({ id: "workflows", icon: "code-branch" });
    addAdminFeature({
      section: "workflows",
      item: { id: "workflows", icon: "code-branch" },
      tabs: [{ id: "executions", route: "adminReports" }],
    });

    assert.deepEqual(paths("workflows"), ["/admin/features/workflows"]);
  });
});
