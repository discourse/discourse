import { visit } from "@ember/test-helpers";
import { test } from "qunit";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

function schemaPage(needs) {
  needs.user({ admin: true });
  needs.pretender((server, helper) => {
    server.get("/admin/site_settings", () =>
      helper.response({
        site_settings: [
          {
            setting: "dsa_community_rules",
            humanized_name: "DSA community rules",
            type: "objects",
            value: "[]",
            schema: {
              name: "rule",
              properties: { ground: { type: "string" } },
            },
          },
        ],
      })
    );
    server.get("/admin/features/registry.json", () =>
      helper.response({
        adminFeatures: { redirects: [] },
        adminTabSettings: {
          "updates/experimental": { common: ["dsa_community_rules"] },
        },
      })
    );
  });
}

acceptance("Admin - Schema, new navigation off", function (needs) {
  schemaPage(needs);

  test("the page stays as it is today", async function (assert) {
    await visit("/admin/schema/dsa_community_rules");

    assert
      .dom(".customize-show-schema__header h2")
      .hasText("Edit dsa_community_rules setting");
    assert.dom(".d-breadcrumbs").doesNotExist();
    assert.false(document.title.includes("DSA community rules"));
  });
});

acceptance("Admin - Schema, new navigation on", function (needs) {
  needs.settings({ admin_new_navigation: true });
  schemaPage(needs);

  test("the page belongs to the setting's tab", async function (assert) {
    await visit("/admin/schema/dsa_community_rules");

    assert
      .dom(".customize-show-schema__header h2")
      .hasText("Edit DSA community rules setting");
    assert
      .dom(".admin-detail-page__breadcrumbs .d-breadcrumbs__item:last-child")
      .hasText("Experimental");
    assert.true(document.title.startsWith("DSA community rules"));
  });
});
