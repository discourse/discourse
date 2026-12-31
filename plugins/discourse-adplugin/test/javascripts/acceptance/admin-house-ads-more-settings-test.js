import { click, currentURL, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { resetAdminFeatures } from "discourse/lib/admin-ia-plugin-features";
import { addAdminFeature } from "discourse/tests/helpers/admin-ia-helpers";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

acceptance("Admin | House ads | More settings", function (needs) {
  needs.user({ admin: true });
  needs.hooks.beforeEach(() =>
    addAdminFeature({
      section: "monetization",
      item: {
        id: "ads",
        name: "Ads",
        icon: "rectangle-ad",
        plugin: "discourse-adplugin",
      },
      tabs: [
        { id: "general", name: "General", settings: ["house_ads_frequency"] },
        {
          id: "house-ads",
          name: "House ads",
          route: "adminPlugins.show.houseAds",
          routeModels: ["discourse-adplugin"],
          plugin: "discourse-adplugin",
        },
      ],
    })
  );
  needs.hooks.afterEach(() => resetAdminFeatures());

  needs.pretender((server, helper) => {
    server.get("/admin/plugins/discourse-adplugin.json", () =>
      helper.response({
        id: "discourse-adplugin",
        name: "discourse-adplugin",
        enabled: true,
      })
    );
    server.get("/admin/plugins/discourse-adplugin/house-ads", () =>
      helper.response({
        house_ads: [{ id: 1, name: "Sale", html: "<p>50% off</p>" }],
        settings: {
          above_site_header: "",
          topic_list_top: "",
          topic_above_post_stream: "",
          topic_above_suggested: "",
          post_bottom: "",
          topic_list_between: "",
          nested_roots_between: "",
        },
      })
    );
    server.get("/admin/config/site_settings.json", () =>
      helper.response({ site_settings: [] })
    );
  });

  test("the page is named after its tab and feature, not the plugin", async function (assert) {
    await visit("/admin/plugins/discourse-adplugin/house-ads");

    assert.true(
      document.title.startsWith("House ads - Ads - Admin - "),
      document.title
    );
    assert.strictEqual(
      this.owner.lookup("service:document-title").pageTitle,
      "Ads",
      "the phone's header names the feature"
    );
  });

  // parity: plugin-adplugin.house-ads.settings.more-settings
  test("More settings opens Ads › General, where the ad plugin's settings live", async function (assert) {
    await visit("/admin/plugins/discourse-adplugin/house-ads");
    await click(
      ".discourse-adplugin__house-ads .horizontal-overflow-nav li:nth-child(2) a"
    );
    await click(".house-ads-settings .btn-default");

    assert.strictEqual(currentURL(), "/admin/features/ads/general");
  });
});
