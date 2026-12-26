import { click, currentURL, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

acceptance("Admin | House ads | More settings", function (needs) {
  needs.user({ admin: true });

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
  });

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
