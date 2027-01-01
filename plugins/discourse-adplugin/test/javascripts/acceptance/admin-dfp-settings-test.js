import { click, currentURL, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import { i18n } from "discourse-i18n";

acceptance("Admin | Google Ad Manager category settings", function (needs) {
  needs.user({ admin: true });

  needs.pretender((server, helper) => {
    server.get("/admin/plugins/discourse-adplugin.json", () =>
      helper.response({
        id: "discourse-adplugin",
        name: "discourse-adplugin",
        enabled: true,
      })
    );
    server.get("/admin/plugins/pluginad/dfp_category_settings", () =>
      helper.response({
        dfp_category_settings: [
          { id: 1, category_id: 1, gam_adunit: "/6355419/Bugs" },
          { id: 2, category_id: 999999, gam_adunit: "/6355419/Gone" },
        ],
      })
    );
  });

  // parity: plugin-adplugin.dfp.list
  test("lists the configured categories by name and opens one", async function (assert) {
    await visit("/admin/plugins/discourse-adplugin/dfp-settings");

    assert.dom(".dfp-category-settings__row").exists({ count: 2 });
    assert
      .dom(".dfp-category-settings__row:first-of-type")
      .includesText("bug")
      .includesText("/6355419/Bugs");
    assert
      .dom(".dfp-category-settings__row:last-of-type")
      .includesText(i18n("admin.adplugin.dfp_settings.unknown_category"));

    await click(".dfp-category-settings__edit");
    assert.strictEqual(
      currentURL(),
      "/admin/plugins/discourse-adplugin/dfp-settings/1/edit"
    );
    assert.dom(".dfp-category-setting-form").exists();
  });
});
