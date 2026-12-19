import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import AdminPageBreadcrumbs from "discourse/admin/components/admin-page-breadcrumbs";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import DBreadcrumbsContainer from "discourse/ui-kit/d-breadcrumbs-container";

const labels = () =>
  [...document.querySelectorAll(".d-breadcrumbs__item")].map((item) =>
    item.textContent.trim()
  );

module("Integration | Component | AdminPageBreadcrumbs", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.currentUser.admin = true;
    sinon.stub(this.owner.lookup("service:router"), "currentRoute").get(() => ({
      name: "adminConfig.developer.settings",
      params: {},
    }));
  });

  test("off: Admin, then the page", async function (assert) {
    this.siteSettings.admin_new_navigation = false;

    await render(
      <template>
        <DBreadcrumbsContainer />
        <AdminPageBreadcrumbs @label="Page" @path="/admin/page" />
      </template>
    );

    assert.deepEqual(labels(), ["Admin", "Page"]);
  });

  test("on: the feature's trail comes between, its crumb once", async function (assert) {
    this.siteSettings.admin_new_navigation = true;

    await render(
      <template>
        <DBreadcrumbsContainer />
        <AdminPageBreadcrumbs @label="Page" @path="/admin/page" />
      </template>
    );

    const trail = labels();
    assert.strictEqual(trail[0], "Admin");
    assert.strictEqual(trail.at(-1), "Page");
    const feature = trail.at(-2);
    assert.true(trail.length > 3, "group or section, then the feature");

    await render(
      <template>
        <DBreadcrumbsContainer />
        <AdminPageBreadcrumbs @label={{feature}} @path="/admin/page" />
      </template>
    );

    assert.deepEqual(
      labels(),
      [...trail.slice(0, -2), feature],
      "a page with the feature's name doesn't repeat it"
    );
  });

  test("a page with child routes gets the trail of the feature owning them", async function (assert) {
    this.siteSettings.admin_new_navigation = false;

    await render(
      <template>
        <DBreadcrumbsContainer />
        <AdminPageBreadcrumbs @route="adminConfig.customize" />
      </template>
    );

    assert.deepEqual(labels(), ["Admin"], "off: as before");

    this.siteSettings.admin_new_navigation = true;

    await render(
      <template>
        <DBreadcrumbsContainer />
        <AdminPageBreadcrumbs @route="adminConfig.customize" />
      </template>
    );

    assert.deepEqual(labels(), ["Admin", "Appearance", "Themes & components"]);
  });
});
