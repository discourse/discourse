import { render, settled, waitFor } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminExplore from "discourse/admin/components/admin-explore";
import {
  addAdminFeature,
  setupPluginFeatures,
} from "discourse/tests/helpers/admin-ia-helpers";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { i18n } from "discourse-i18n";

const titles = () =>
  [
    ...document.querySelectorAll(".admin-explore .admin-feature-tile__title"),
  ].map((title) => title.textContent.trim());

module("Integration | Component | AdminExplore", function (hooks) {
  setupRenderingTest(hooks);
  setupPluginFeatures(hooks);

  hooks.beforeEach(function () {
    this.owner
      .lookup("service:current-user")
      .setProperties({ admin: true, moderator: false, staff: true });
    pretender.get("/admin/features/explore.json", () =>
      response({ suggestions: [] })
    );
  });

  test("shows the server's suggestions first, then a link to all features", async function (assert) {
    pretender.get("/admin/features/explore.json", () =>
      response({ suggestions: [{ kind: "setup_wizard" }] })
    );

    await render(<template><AdminExplore /></template>);

    assert.strictEqual(
      titles()[0],
      i18n("admin.new_navigation.explore.setup_wizard.title")
    );
    assert.dom(".admin-explore__all").hasAttribute("href", "/admin/features");
  });

  test("still suggests new features when suggestions fail", async function (assert) {
    pretender.get("/admin/features/explore.json", () => response(500, {}));
    addAdminFeature({
      section: "analytics",
      item: { id: "insights", name: "Insights", isNew: true },
      tabs: [{ id: "one", route: "adminReports" }],
    });

    await render(<template><AdminExplore /></template>);

    assert.true(titles().includes("Insights"));
  });

  test("waits for the suggestions before saying there are none", async function (assert) {
    let answer;
    pretender.get(
      "/admin/features/explore.json",
      () => new Promise((resolve) => (answer = resolve))
    );

    render(<template><AdminExplore /></template>);
    await waitFor(".admin-explore .spinner");
    assert.dom(".admin-explore__empty").doesNotExist();

    answer(response({ suggestions: [] }));
    await settled();
    assert.dom(".admin-explore .spinner").doesNotExist();
  });

  test("a new feature goes once one of its pages was opened, wherever that is", async function (assert) {
    const feature = (id, route) => ({
      section: "analytics",
      item: { id, name: id, isNew: true },
      tabs: [{ id: "one", route }],
    });
    addAdminFeature(feature("own-page", "adminReports"));
    addAdminFeature(feature("in-place", "adminEmojis"));
    addAdminFeature(feature("unopened", "adminBadges"));
    const at = new Date().toISOString();
    pretender.get("/admin/features/history.json", () =>
      response({
        visits: ["/admin/reports", "/admin/features/in-place"].map((url) => ({
          url,
          title: url,
          icon: "gear",
          at,
        })),
      })
    );

    await render(<template><AdminExplore /></template>);

    assert.true(titles().includes("unopened"));
    assert.false(titles().includes("own-page"), "opened outside its feature");
    assert.false(titles().includes("in-place"), "opened as its page of cards");
  });

  test("moderators get only features they can use", async function (assert) {
    this.owner
      .lookup("service:current-user")
      .setProperties({ admin: false, moderator: true, staff: true });
    addAdminFeature({
      section: "appearance",
      item: { id: "admins-only", name: "Admins only", isNew: true },
      tabs: [{ id: "one", route: "adminReports" }],
    });
    addAdminFeature({
      section: "analytics",
      item: { id: "insights", name: "Insights", isNew: true },
      tabs: [{ id: "one", route: "adminReports", moderator: true }],
    });

    await render(<template><AdminExplore /></template>);

    assert.true(titles().includes("Insights"));
    assert.false(titles().includes("Admins only"));
  });
});
