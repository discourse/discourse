import { currentURL, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

const FEATURE = "/admin/features/moderation/logs-and-screening";

function logs(needs) {
  needs.pretender((server, helper) => {
    server.get("/admin/logs/screened_urls.json", () =>
      helper.response([
        {
          domain: "spam.example.com",
          action: "do_nothing",
          match_count: 2,
          last_match_at: null,
          created_at: "2026-01-01T00:00:00Z",
        },
      ])
    );
    server.get("/admin/features/registry.json", () =>
      helper.response({
        adminFeatures: { features: [], tabs: [], redirects: [] },
        adminTabSettings: {},
      })
    );
  });
}

acceptance(
  "Admin - Logs & screening feature, new navigation off",
  function (needs) {
    needs.user({ admin: true });
    logs(needs);

    test("today's screened URLs page stays", async function (assert) {
      await visit("/admin/logs/screened_urls");

      assert.strictEqual(currentURL(), "/admin/logs/screened_urls");
      assert.dom(".screened-urls td.domain").hasText("spam.example.com");
      assert.dom(".admin-feature-tab").doesNotExist();
    });
  }
);

acceptance(
  "Admin - Logs & screening feature, new navigation on",
  function (needs) {
    needs.user({ admin: true });
    needs.settings({ admin_new_navigation: true });
    logs(needs);

    test("the Screened URLs tab lists them in place", async function (assert) {
      await visit(`${FEATURE}/screened-urls`);

      assert.strictEqual(currentURL(), `${FEATURE}/screened-urls`);
      assert
        .dom(
          ".admin-feature-tab[data-tab-id='screened-urls'] .screened-urls td.domain"
        )
        .hasText("spam.example.com");
      assert.dom(".admin-feature-tab__page").doesNotExist();
    });

    test("today's screened URLs page URL opens the tab", async function (assert) {
      await visit("/admin/logs/screened_urls");

      assert.strictEqual(currentURL(), `${FEATURE}/screened-urls`);
      assert.dom(".admin-feature-tab .screened-urls").exists();
    });
  }
);

acceptance(
  "Admin - Logs & screening feature, new navigation on, moderator",
  function (needs) {
    needs.user({ admin: false, moderator: true });
    needs.settings({ admin_new_navigation: true });
    logs(needs);

    test("the tab lists screened URLs in place, and today's page stays", async function (assert) {
      await visit(`${FEATURE}/screened-urls`);

      assert.dom(".admin-feature-tab .screened-urls td.domain").exists();

      await visit("/admin/logs/screened_urls");

      assert.strictEqual(currentURL(), "/admin/logs/screened_urls");
    });
  }
);
