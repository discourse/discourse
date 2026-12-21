import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import { featureBreadcrumbs } from "discourse/admin/lib/admin-ia-breadcrumbs";
import { findAdminIaFeature } from "discourse/admin/lib/admin-ia-registry";

const admin = { admin: true };
const paths = (itemId) => {
  const { section, item } = findAdminIaFeature(itemId);
  return featureBreadcrumbs(section, item, admin).map((crumb) => crumb.path);
};

module("Unit | Lib | admin-ia-breadcrumbs", function (hooks) {
  setupTest(hooks);

  test("a feature on a page of cards follows that page", function (assert) {
    assert.deepEqual(paths("composer"), [
      "/admin/features/writing",
      "/admin/features/composer",
    ]);
  });

  test("a feature the sidebar links to sits right under Admin", function (assert) {
    assert.deepEqual(paths("search"), ["/admin/features/search"]);
    assert.deepEqual(paths("about-your-site"), [
      "/admin/features/about-your-site",
    ]);
  });

  test("a feature without a page of cards sits right under Admin", function (assert) {
    assert.deepEqual(paths("updates"), ["/admin/features/updates"]);
  });
});
