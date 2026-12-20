import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import { loadAdminFeatureData } from "discourse/lib/admin-ia-plugin-features";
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
});
