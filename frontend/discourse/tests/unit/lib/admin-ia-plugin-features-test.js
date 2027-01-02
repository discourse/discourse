import { getOwner } from "@ember/owner";
import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import sinon from "sinon";
import { changesPluginPages } from "discourse/admin/lib/admin-ia-registry";
import { loadAdminFeatureData } from "discourse/lib/admin-ia-plugin-features";
import {
  resetAdminIaRouter,
  setAdminIaRouter,
} from "discourse/lib/admin-ia-routes";
import { adminIaCoreSections } from "discourse/lib/admin-ia-sections";
import PreloadStore from "discourse/lib/preload-store";
import DiscourseURL from "discourse/lib/url";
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

  test("a page of a plugin saved as off on the way there opens its feature", function (assert) {
    const adminIa = PreloadStore.get("adminIa");
    PreloadStore.store("adminIa", {
      sections: [{ id: "one", icon: "gear" }],
      features: [
        {
          section: "one",
          item: { id: "a" },
          tabs: [
            { id: "list", route: "a", plugin: "a" },
            { id: "settings", plugin: "a" },
          ],
        },
      ],
    });
    PreloadStore.store("adminFeatures", { pluginSwitches: { a: "a_enabled" } });
    const redirectTo = sinon.stub(DiscourseURL, "redirectTo");
    const abort = sinon.spy();
    const toggles = getOwner(this).lookup("service:admin-feature-toggles");
    const on = sinon.stub(toggles.router, "on");

    toggles.loadPluginPages({ a_enabled: false }, { leaving: true });
    const leave = on.withArgs("routeWillChange").firstCall.args[1];
    leave({ to: { name: "elsewhere" }, abort });
    assert.false(abort.called, "other pages open");

    leave({ to: { name: "a" }, abort });
    assert.true(abort.calledOnce);
    assert.true(redirectTo.calledOnceWith("/admin/features/a"));

    PreloadStore.store("adminIa", adminIa);
  });
});
