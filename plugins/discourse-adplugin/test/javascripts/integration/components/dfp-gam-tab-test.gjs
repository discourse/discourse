import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminFeatureTab from "discourse/admin/components/admin-feature-tab";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { i18n } from "discourse-i18n";

module("Integration | Component | Ads DFP / GAM tab", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    pretender.get("/admin/config/site_settings.json", () =>
      response({
        site_settings: [
          {
            setting: "dfp_publisher_id",
            description: "",
            default: "",
            value: "",
            type: "string",
            category: "required",
          },
        ],
      })
    );
    pretender.get("/admin/plugins/pluginad/dfp_category_settings", () =>
      response({
        dfp_category_settings: [
          { id: 1, category_id: 3, gam_adunit: "/6355419/Travel" },
        ],
      })
    );
  });

  test("shows the global settings, then the category targeting", async function (assert) {
    const item = { id: "ads" };
    const tab = { id: "dfp-gam", name: "DFP / GAM", hasSettings: true };
    const settings = { common: ["dfp_publisher_id"] };

    await render(
      <template>
        <AdminFeatureTab @item={{item}} @settings={{settings}} @tab={{tab}} />
      </template>
    );

    assert
      .dom("[data-group='ad_network_setup'] [data-name='dfp_publisher_id']")
      .exists();
    assert
      .dom(".discourse-adplugin__dfp-category-targeting")
      .includesText(
        i18n("admin.adplugin.dfp_settings.category_targeting_title")
      );
    assert.dom(".dfp-category-settings__value").includesText("/6355419/Travel");
    assert.dom(".admin-feature-tab__page").doesNotExist();
  });

  test("other tabs don't show the category targeting", async function (assert) {
    const item = { id: "ads" };
    const tab = { id: "adbutler", name: "AdButler", hasSettings: true };
    const settings = { common: ["dfp_publisher_id"] };

    await render(
      <template>
        <AdminFeatureTab @item={{item}} @settings={{settings}} @tab={{tab}} />
      </template>
    );

    assert.dom(".discourse-adplugin__dfp-category-targeting").doesNotExist();
  });
});
