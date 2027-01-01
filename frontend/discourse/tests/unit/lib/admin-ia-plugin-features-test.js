import { getOwner } from "@ember/owner";
import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import sinon from "sinon";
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
import DiscourseURL from "discourse/lib/url";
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
    const { dirtySiteSettings } = toggles.siteSettingChangeTracker;

    toggles.loadPluginPages({ a_enabled: false }, { leaving: true });
    const leave = on.withArgs("routeWillChange").firstCall.args[1];
    leave({ to: { name: "elsewhere" }, abort });
    assert.false(abort.called, "other pages open");

    dirtySiteSettings.add({});
    leave({ to: { name: "a" }, abort });
    assert.false(abort.called, "unsaved changes are asked about first");

    dirtySiteSettings.clear();
    leave({ to: { name: "a" }, abort });
    assert.true(abort.calledOnce);
    assert.true(redirectTo.calledOnceWith("/admin/features/one/a"));

    PreloadStore.store("adminIa", adminIa);
  });
});
