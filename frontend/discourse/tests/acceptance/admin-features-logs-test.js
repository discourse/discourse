import { currentURL, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import { i18n } from "discourse-i18n";

const FEATURE = "/admin/features/moderation/logs-and-screening";

const ROW = {
  match_count: 2,
  last_match_at: null,
  created_at: "2026-01-01T00:00:00Z",
};

function logs(needs) {
  needs.pretender((server, helper) => {
    server.get("/admin/logs/screened_emails.json", () =>
      helper.response([
        {
          ...ROW,
          id: 1,
          email: "spammer@example.com",
          action: "block",
          ip_address: "10.0.0.1",
        },
      ])
    );
    server.get("/admin/logs/screened_ip_addresses.json", () =>
      helper.response([
        { ...ROW, id: 2, ip_address: "10.0.0.2", action_name: "block" },
      ])
    );
    server.get("/admin/logs/screened_urls.json", () =>
      helper.response([
        { ...ROW, domain: "spam.example.com", action: "do_nothing" },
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

const tab = (id) => `.admin-feature-tab[data-tab-id='${id}']`;

acceptance(
  "Admin - Logs & screening feature, new navigation off",
  function (needs) {
    needs.user({ admin: true, can_see_emails: true, can_see_ip: true });
    logs(needs);

    test("today's screened lists stay", async function (assert) {
      await visit("/admin/logs/screened_urls");

      assert.strictEqual(currentURL(), "/admin/logs/screened_urls");
      assert.dom(".screened-urls td.domain").hasText("spam.example.com");
      assert.dom(".admin-feature-tab").doesNotExist();

      await visit("/admin/logs/screened_emails");

      assert.strictEqual(currentURL(), "/admin/logs/screened_emails");
      assert.dom(".screened-emails td.email").hasText("spammer@example.com");

      await visit("/admin/logs/screened_ip_addresses");

      assert.strictEqual(currentURL(), "/admin/logs/screened_ip_addresses");
      assert.dom(".screened-ip-addresses .admin-list-item").exists();
      assert.dom(".admin-feature-tab").doesNotExist();
    });
  }
);

acceptance(
  "Admin - Logs & screening feature, new navigation on",
  function (needs) {
    needs.user({ admin: true, can_see_emails: true, can_see_ip: true });
    needs.settings({ admin_new_navigation: true });
    logs(needs);

    test("the screened tabs list them in place", async function (assert) {
      await visit(`${FEATURE}/screened-urls`);

      assert.strictEqual(currentURL(), `${FEATURE}/screened-urls`);
      assert
        .dom(`${tab("screened-urls")} .screened-urls td.domain`)
        .hasText("spam.example.com");
      assert.dom(".admin-feature-tab__page").doesNotExist();

      await visit(`${FEATURE}/screened-emails`);

      assert
        .dom(`${tab("screened-emails")} .screened-emails td.email`)
        .hasText("spammer@example.com");
      assert.dom(".admin-feature-tab__page").doesNotExist();

      await visit(`${FEATURE}/screened-ips`);

      assert
        .dom(`${tab("screened-ips")} .screened-ip-addresses .admin-list-item`)
        .exists();
      assert.dom(".admin-feature-tab__page").doesNotExist();
    });

    test("today's screened lists' URLs open the tabs", async function (assert) {
      await visit("/admin/logs/screened_urls");

      assert.strictEqual(currentURL(), `${FEATURE}/screened-urls`);
      assert.dom(".admin-feature-tab .screened-urls").exists();

      await visit("/admin/logs/screened_emails");

      assert.strictEqual(currentURL(), `${FEATURE}/screened-emails`);
      assert.dom(".admin-feature-tab .screened-emails").exists();

      await visit("/admin/logs/screened_ip_addresses");

      assert.strictEqual(currentURL(), `${FEATURE}/screened-ips`);
      assert.dom(".admin-feature-tab .screened-ip-addresses").exists();
    });
  }
);

acceptance(
  "Admin - Logs & screening feature, new navigation on, moderator",
  function (needs) {
    needs.user({
      admin: false,
      moderator: true,
      can_see_emails: false,
      can_see_ip: false,
    });
    needs.settings({ admin_new_navigation: true });
    logs(needs);

    test("the tabs list screened URLs in place, and today's page stays", async function (assert) {
      await visit(`${FEATURE}/screened-urls`);

      assert.dom(".admin-feature-tab .screened-urls td.domain").exists();

      await visit("/admin/logs/screened_urls");

      assert.strictEqual(currentURL(), "/admin/logs/screened_urls");
    });

    test("tabs whose page needs a permission they lack say so", async function (assert) {
      await visit(`${FEATURE}/screened-emails`);

      assert.dom(".screened-emails").doesNotExist();
      assert
        .dom(".admin-feature-tab__not-allowed .empty-state__title")
        .hasText(i18n("admin.new_navigation.tab.not_allowed"));

      await visit(`${FEATURE}/screened-ips`);

      assert.dom(".screened-ip-addresses").doesNotExist();
      assert.dom(".admin-feature-tab__not-allowed").exists();
    });
  }
);
