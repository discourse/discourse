import { click, currentURL, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { addAdminFeature } from "discourse/tests/helpers/admin-ia-helpers";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

function stubHouseAds(server, helper) {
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
  server.get("/admin/site_settings", () =>
    helper.response({
      site_settings: [
        {
          setting: "house_ads_frequency",
          description: "How often house ads show",
          default: "100",
          value: "100",
          category: "ad_plugin",
          type: "integer",
        },
      ],
    })
  );
}

acceptance("Admin | House ads | More settings", function (needs) {
  needs.user({ admin: true });

  needs.pretender(stubHouseAds);

  // parity: plugin-adplugin.house-ads.settings.more-settings
  test("More settings opens the ad plugin's site settings category", async function (assert) {
    await visit("/admin/plugins/discourse-adplugin/house-ads");
    await click(
      ".discourse-adplugin__house-ads .horizontal-overflow-nav li:nth-child(2) a"
    );
    await click(".house-ads-settings .btn-default");

    assert.strictEqual(currentURL(), "/admin/site_settings/category/ad_plugin");
    assert.dom(".row.setting[data-setting='house_ads_frequency']").exists();
  });
});

acceptance("Admin | House ads | New navigation on", function (needs) {
  needs.user({ admin: true });
  needs.settings({ admin_new_navigation: true });
  needs.pretender((server, helper) => {
    stubHouseAds(server, helper);
    server.get("/admin/features/registry.json", () =>
      helper.response({
        adminFeatures: { redirects: [] },
        adminTabSettings: {},
      })
    );
  });

  test("an ad's page names its tab in the breadcrumbs", async function (assert) {
    addAdminFeature({
      section: "monetization",
      item: { id: "ads", name: "Ads", plugin: "discourse-adplugin" },
      tabs: [
        { id: "general", name: "General", settings: [] },
        {
          id: "house-ads",
          name: "House ads",
          route: "adminPlugins.show.houseAds",
          routeModels: ["discourse-adplugin"],
          plugin: "discourse-adplugin",
        },
      ],
    });
    const crumbs = () =>
      [...document.querySelectorAll(".d-breadcrumbs__item")].map((item) =>
        item.textContent.trim()
      );

    await visit("/admin/plugins/discourse-adplugin/house-ads/1");
    const trail = crumbs();
    assert.deepEqual(trail.slice(-2), ["Ads", "House ads"]);

    await visit("/admin/plugins/discourse-adplugin/house-ads/new");
    await visit("/admin/plugins/discourse-adplugin/house-ads/1");
    assert.deepEqual(crumbs(), trail, "the same trail from another ad's page");

    await visit("/admin/plugins/discourse-adplugin/house-ads");
    assert.strictEqual(crumbs().at(-1), "Ads", "the tab's own page");
  });
});
