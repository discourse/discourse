import { getOwner } from "@ember/owner";
import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import {
  changesPluginPages,
  loadAdminFeatureData,
  moderatorOverview,
  resetAdminFeatures,
} from "discourse/admin/lib/admin-ia-plugin-features";
import {
  resetAdminIaRouter,
  setAdminIaRouter,
} from "discourse/admin/lib/admin-ia-routes";
import PreloadStore from "discourse/lib/preload-store";
import pretender, { response } from "discourse/tests/helpers/create-pretender";

module("Unit | Lib | admin-ia-plugin-features", function (hooks) {
  setupTest(hooks);

  hooks.afterEach(function () {
    PreloadStore.remove("adminFeatures");
    PreloadStore.remove("adminTabSettings");
    resetAdminFeatures();
  });

  test("loadAdminFeatureData fetches the staff feature data once without a preload", async function (assert) {
    let requests = 0;
    pretender.get("/admin/features/registry.json", () => {
      requests++;
      return response({
        adminFeatures: { redirects: [], moderatorOverviews: ["summaries"] },
        adminTabSettings: { "summaries/settings": { common: ["x"] } },
      });
    });
    PreloadStore.store("adminTabSettings", { kept: {} });

    assert.false(moderatorOverview("summaries"), "nothing before it loads");

    await Promise.all([loadAdminFeatureData(), loadAdminFeatureData()]);
    await loadAdminFeatureData();

    assert.strictEqual(requests, 1);
    assert.true(moderatorOverview("summaries"));
    assert.deepEqual(
      PreloadStore.get("adminTabSettings"),
      { kept: {} },
      "keeps data already there"
    );
  });

  test("loadAdminFeatureData uses the data an admin page preloaded", async function (assert) {
    let requests = 0;
    pretender.get("/admin/features/registry.json", () => {
      requests++;
      return response({});
    });
    PreloadStore.store("adminFeatures", {
      redirects: [],
      moderatorOverviews: ["dashboard"],
    });

    await loadAdminFeatureData();

    assert.strictEqual(requests, 0, "doesn't fetch the registry");
    assert.true(moderatorOverview("dashboard"));
  });

  test("changesPluginPages asks for a page load only when a plugin with pages was turned on or off", function (assert) {
    const adminIa = PreloadStore.get("adminIa");
    PreloadStore.store("adminIa", {
      sections: [],
      features: [
        { item: { id: "a" }, tabs: [{ id: "list", route: "a", plugin: "a" }] },
        { item: { id: "b" }, tabs: [{ id: "settings", plugin: "b" }] },
      ],
    });
    PreloadStore.store("adminFeatures", {
      pluginSwitches: { a: "a_enabled", b: "b_enabled" },
    });
    setAdminIaRouter({
      urlFor() {
        throw new Error("no such route");
      },
    });

    assert.true(changesPluginPages({ title: "x", a_enabled: "true" }));
    const toggles = getOwner(this).lookup("service:admin-feature-toggles");
    toggles.saved({ a_enabled: true });
    assert.true(toggles.session.requiresRefresh, "the next page loads fully");
    toggles.session.requiresRefresh = false;

    assert.false(changesPluginPages({ a_enabled: false }), "already gone");
    assert.false(changesPluginPages({ b_enabled: true }), "has no pages");

    resetAdminIaRouter();
    assert.false(changesPluginPages({ a_enabled: true }), "already loaded");
    assert.true(changesPluginPages({ a_enabled: false }), "its pages go");
    assert.false(changesPluginPages({ b_enabled: false }), "had no pages");

    PreloadStore.store("adminIa", adminIa);
  });
});
