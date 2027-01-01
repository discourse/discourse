import { findAll, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminFeatureTab from "discourse/admin/components/admin-feature-tab";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { i18n } from "discourse-i18n";

const CARD = ".admin-settings-form .discourse-adplugin__dfp-category-targeting";

const addActions = () =>
  findAll(`${CARD} .btn`).filter(
    (button) =>
      button.textContent.trim() === i18n("admin.adplugin.dfp_settings.add")
  );

function stubCategorySettings(settings) {
  pretender.get("/admin/plugins/pluginad/dfp_category_settings", () =>
    response({ dfp_category_settings: settings })
  );
}

// As config/admin_features.yml declares it.
const dfpGamTab = () => ({
  id: "dfp-gam",
  name: "DFP / GAM",
  hasSettings: true,
  route: "adminPlugins.show.dfpSettings",
  routeModels: ["discourse-adplugin"],
  replacesPage: true,
  groups: [{ id: "ad_network_setup", settings: ["dfp_publisher_id"] }],
});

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
  });

  test("shows the global settings, then the category targeting card, and no button to today's page", async function (assert) {
    stubCategorySettings([
      { id: 1, category_id: 3, gam_adunit: "/6355419/Travel" },
    ]);
    const item = { id: "ads" };
    const tab = dfpGamTab();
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
      .dom(`${CARD}.admin-config-area-card .admin-config-area-card__title`)
      .hasText(i18n("admin.adplugin.dfp_settings.category_targeting_title"));
    assert
      .dom(`${CARD} .dfp-category-settings__value`)
      .hasText("/6355419/Travel");
    assert.strictEqual(addActions().length, 1, "one add action");
    assert
      .dom(addActions()[0])
      .hasClass("discourse-adplugin__dfp-category-add", "in the card's header");
    assert.dom(".admin-feature-tab__page").doesNotExist();
  });

  test("an empty list's call to action is the only add action", async function (assert) {
    stubCategorySettings([]);
    const item = { id: "ads" };
    const tab = dfpGamTab();
    const settings = { common: ["dfp_publisher_id"] };

    await render(
      <template>
        <AdminFeatureTab @item={{item}} @settings={{settings}} @tab={{tab}} />
      </template>
    );

    assert.strictEqual(addActions().length, 1, "one add action");
    assert
      .dom(addActions()[0])
      .hasClass(
        "admin-config-area-empty-list__cta-button",
        "the empty state's"
      );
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
