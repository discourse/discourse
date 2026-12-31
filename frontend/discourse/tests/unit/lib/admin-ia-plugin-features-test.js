import { getOwner } from "@ember/owner";
import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import { bringsPluginPages } from "discourse/admin/lib/admin-ia-registry";
import { loadAdminFeatureData } from "discourse/lib/admin-ia-plugin-features";
import {
  resetAdminIaRouter,
  setAdminIaRouter,
} from "discourse/lib/admin-ia-routes";
import { adminIaCoreSections } from "discourse/lib/admin-ia-sections";
import PreloadStore from "discourse/lib/preload-store";
import pretender, { response } from "discourse/tests/helpers/create-pretender";

module("Unit | Lib | admin-ia-plugin-features", function (hooks) {
  setupTest(hooks);

  hooks.afterEach(function () {
    PreloadStore.remove("adminFeatures");
    PreloadStore.remove("adminTabSettings");
  });

  test("loadAdminFeatureData loads the admin navigation once", async function (assert) {
    let requests = 0;
    pretender.get("/admin/features/registry.json", () => {
      requests++;
      return response({
        adminIa: {
          sections: [{ id: "ai", icon: "robot" }],
          features: [{ section: "ai", item: { id: "summaries" }, tabs: [] }],
        },
        adminFeatures: { redirects: [], moderatorOverviews: [] },
        adminTabSettings: { "summaries/settings": { common: ["x"] } },
      });
    });
    PreloadStore.remove("adminIa");
    PreloadStore.store("adminTabSettings", { kept: {} });

    assert.deepEqual(adminIaCoreSections(), [], "nothing before it loads");

    await Promise.all([loadAdminFeatureData(), loadAdminFeatureData()]);
    await loadAdminFeatureData();

    assert.strictEqual(requests, 1);
    assert.deepEqual(
      adminIaCoreSections()[0].items.map((item) => item.id),
      ["summaries"]
    );
    assert.deepEqual(
      PreloadStore.get("adminTabSettings"),
      { kept: {} },
      "keeps data already there"
    );
  });

  test("bringsPluginPages asks for a page load only when a plugin with pages was turned on", function (assert) {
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

    assert.true(bringsPluginPages({ title: "x", a_enabled: "true" }));
    const toggles = getOwner(this).lookup("service:admin-feature-toggles");
    toggles.saved({ a_enabled: true });
    assert.true(toggles.session.requiresRefresh, "the next page loads fully");
    toggles.session.requiresRefresh = false;

    assert.false(bringsPluginPages({ a_enabled: false }), "turned off");
    assert.false(bringsPluginPages({ b_enabled: true }), "has no pages");

    resetAdminIaRouter();
    assert.false(bringsPluginPages({ a_enabled: true }), "already loaded");

    PreloadStore.store("adminIa", adminIa);
  });
});
