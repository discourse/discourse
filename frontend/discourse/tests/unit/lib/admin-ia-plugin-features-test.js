import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import {
  loadAdminFeatureData,
  moderatorOverview,
  pluginFeatureItems,
  resetAdminFeatures,
} from "discourse/admin/lib/admin-ia-plugin-features";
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
        adminFeatures: {
          features: [{ section: "ai", item: { id: "summaries" }, tabs: [] }],
          tabs: [],
          redirects: [],
        },
        adminTabSettings: { "summaries/settings": { common: ["x"] } },
      });
    });
    PreloadStore.store("adminTabSettings", { kept: {} });

    assert.deepEqual(pluginFeatureItems("ai"), [], "nothing before it loads");

    await Promise.all([loadAdminFeatureData(), loadAdminFeatureData()]);
    await loadAdminFeatureData();

    assert.strictEqual(requests, 1);
    assert.deepEqual(
      pluginFeatureItems("ai").map((item) => item.id),
      ["summaries"]
    );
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
});
