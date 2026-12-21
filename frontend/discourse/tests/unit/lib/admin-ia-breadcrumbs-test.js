import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import { featureBreadcrumbs } from "discourse/admin/lib/admin-ia-breadcrumbs";
import { findAdminIaFeature } from "discourse/admin/lib/admin-ia-registry";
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

  test("a feature on a page of cards follows that page", function (assert) {
    assert.deepEqual(paths("composer"), [
      "/admin/features/writing",
      "/admin/features/composer",
    ]);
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

  test("a feature in a plugin's own section sits under its group's page", function (assert) {
    addAdminSection({ id: "workflows", icon: "code-branch" });
    addAdminSection({ id: "workflow-monitoring", icon: "chart-line" });
    addAdminFeature({
      section: "workflows",
      item: { id: "workflow-list", icon: "code-branch" },
      tabs: [{ id: "workflows", route: "adminReports" }],
    });
    addAdminFeature({
      section: "workflow-monitoring",
      item: { id: "workflow-executions", icon: "clock-rotate-left" },
      tabs: [{ id: "executions", route: "adminReports" }],
    });

    assert.deepEqual(paths("workflow-executions"), [
      "/admin/features/workflows",
      "/admin/features/workflow-executions",
    ]);
    assert.deepEqual(paths("workflow-list"), [
      "/admin/features/workflows",
      "/admin/features/workflow-list",
    ]);
  });
});
