import { module, test } from "qunit";
import {
  adminPageRoute,
  todaysRoute,
  transitionToAdminPage,
} from "discourse/admin/lib/admin-detail-routes";

module("Unit | Lib | admin-detail-routes", function () {
  test("keeps today's routes while the new navigation is off", function (assert) {
    const siteSettings = { admin_new_navigation: false };

    assert.deepEqual(
      adminPageRoute("adminCustomizeFormTemplates.edit", [3], siteSettings),
      { route: "adminCustomizeFormTemplates.edit", models: [3] }
    );
    assert.deepEqual(
      adminPageRoute("adminCustomizeFormTemplates.index", [], siteSettings),
      { route: "adminCustomizeFormTemplates.index", models: [] }
    );
    assert.deepEqual(
      adminPageRoute("adminUserFields.edit", [3], siteSettings),
      { route: "adminUserFields.edit", models: [3] }
    );
    assert.deepEqual(adminPageRoute("adminPermalinks", [], siteSettings), {
      route: "adminPermalinks",
      models: [],
    });
    assert.deepEqual(adminPageRoute("adminBadges.show", [2], siteSettings), {
      route: "adminBadges.show",
      models: [2],
    });
    assert.deepEqual(adminPageRoute("adminBotsNew", [], siteSettings), {
      route: "adminBotsNew",
      models: [],
    });
    assert.deepEqual(adminPageRoute("adminUser", [2], siteSettings), {
      route: "adminUser",
      models: [2],
    });
    assert.deepEqual(
      adminPageRoute("adminConfig.mcp.clients.show", [8], siteSettings),
      { route: "adminConfig.mcp.clients.show", models: [8] }
    );
    assert.deepEqual(adminPageRoute("adminUser.badges", [2], siteSettings), {
      route: "adminUser.badges",
      models: [2],
    });
    assert.deepEqual(
      adminPageRoute("adminConfig.mcp.access", [], siteSettings),
      { route: "adminConfig.mcp.access", models: [] }
    );
  });

  test("links to the pages under the feature tab while it's on", function (assert) {
    const siteSettings = { admin_new_navigation: true };

    assert.deepEqual(
      adminPageRoute("adminCustomizeFormTemplates.edit", [3], siteSettings),
      { route: "adminFormTemplateEdit", models: [3] }
    );
    assert.deepEqual(
      adminPageRoute(
        "adminCustomizeFormTemplates.translations",
        [3],
        siteSettings
      ),
      { route: "adminFormTemplateTranslations", models: [3] }
    );
    assert.deepEqual(
      adminPageRoute("adminCustomizeFormTemplates.new", [], siteSettings),
      { route: "adminFormTemplateNew", models: [] }
    );
    assert.deepEqual(
      adminPageRoute("adminCustomizeFormTemplates.index", [], siteSettings),
      {
        route: "adminFeatures.item.tab",
        models: ["community", "composer", "form-templates"],
      },
      "the list is the feature tab"
    );
    assert.deepEqual(
      adminPageRoute("adminUserFields.edit", [3], siteSettings),
      { route: "adminUserFieldEdit", models: [3] }
    );
    assert.deepEqual(adminPageRoute("adminUserFields.new", [], siteSettings), {
      route: "adminUserFieldNew",
      models: [],
    });
    assert.deepEqual(
      adminPageRoute("adminUserFields.index", [], siteSettings),
      {
        route: "adminFeatures.item.tab",
        models: ["members", "user-fields", "user-fields"],
      }
    );
    assert.deepEqual(
      adminPageRoute("adminPermalinks.edit", [38], siteSettings),
      { route: "adminPermalink", models: [38] }
    );
    assert.deepEqual(adminPageRoute("adminPermalinks.new", [], siteSettings), {
      route: "adminPermalinkNew",
      models: [],
    });
    assert.deepEqual(adminPageRoute("adminPermalinks", [], siteSettings), {
      route: "adminFeatures.item.tab",
      models: ["site", "tracking-and-seo", "permalinks"],
    });
    assert.deepEqual(
      adminPageRoute("adminConfig.flags.edit", [9], siteSettings),
      { route: "adminFlag", models: [9] }
    );
    assert.deepEqual(adminPageRoute("adminConfig.flags", [], siteSettings), {
      route: "adminFeatures.item.tab",
      models: ["moderation", "moderation", "flags"],
    });
    assert.deepEqual(adminPageRoute("adminBadges.show", [1], siteSettings), {
      route: "adminBadge",
      models: [1],
    });
    assert.deepEqual(
      adminPageRoute("adminBadges.award", ["new"], siteSettings),
      { route: "adminBadgeAward", models: ["new"] }
    );
    assert.deepEqual(adminPageRoute("adminBadges.index", [], siteSettings), {
      route: "adminFeatures.item.tab",
      models: ["members", "badges", "badges"],
    });
    assert.deepEqual(adminPageRoute("adminApiKeys.show", [3], siteSettings), {
      route: "adminApiKey",
      models: [3],
    });
    assert.deepEqual(adminPageRoute("adminApiKeys.new", [], siteSettings), {
      route: "adminApiKeyNew",
      models: [],
    });
    assert.deepEqual(adminPageRoute("adminApiKeys.index", [], siteSettings), {
      route: "adminFeatures.item.tab",
      models: ["developers", "api-keys", "api-keys"],
    });
    assert.deepEqual(adminPageRoute("adminWebHooks.show", [1], siteSettings), {
      route: "adminWebHook",
      models: [1],
    });
    assert.deepEqual(adminPageRoute("adminWebHooks.edit", [1], siteSettings), {
      route: "adminWebHookEdit",
      models: [1],
    });
    assert.deepEqual(adminPageRoute("adminWebHooks.new", [], siteSettings), {
      route: "adminWebHookNew",
      models: [],
    });
    assert.deepEqual(adminPageRoute("adminWebHooks", [], siteSettings), {
      route: "adminFeatures.item.tab",
      models: ["developers", "webhooks", "settings"],
    });
    assert.deepEqual(adminPageRoute("adminEmojis.new", [], siteSettings), {
      route: "adminEmojiNew",
      models: [],
    });
    assert.deepEqual(adminPageRoute("adminEmojis.import", [], siteSettings), {
      route: "adminEmojiImport",
      models: [],
    });
    assert.deepEqual(adminPageRoute("adminEmojis.index", [], siteSettings), {
      route: "adminFeatures.item.tab",
      models: ["community", "emoji-and-reactions", "emoji"],
    });
    assert.deepEqual(
      adminPageRoute("adminEmailTemplates.edit", ["digest"], siteSettings),
      { route: "adminEmailTemplateEdit", models: ["digest"] }
    );
    assert.deepEqual(adminPageRoute("adminEmailTemplates", [], siteSettings), {
      route: "adminFeatures.item.tab",
      models: ["site", "email-settings", "templates"],
    });
    assert.deepEqual(
      adminPageRoute("adminConfig.colorPalettes.show", [2], siteSettings),
      { route: "adminColorPalette", models: [2] }
    );
    assert.deepEqual(
      adminPageRoute("adminConfig.colorPalettes", [], siteSettings),
      {
        route: "adminFeatures.item.tab",
        models: ["appearance", "branding", "color-palettes"],
      }
    );
    assert.deepEqual(
      adminPageRoute("adminConfig.colorPalettes.index", [], siteSettings),
      {
        route: "adminFeatures.item.tab",
        models: ["appearance", "branding", "color-palettes"],
      }
    );
    assert.deepEqual(
      adminPageRoute("adminSiteText.edit", ["site.test"], siteSettings),
      { route: "adminSiteTextEdit", models: ["site.test"] }
    );
    assert.deepEqual(adminPageRoute("adminSiteText.index", [], siteSettings), {
      route: "adminFeatures.item.tab",
      models: ["site", "localization", "site-texts"],
    });
    assert.deepEqual(adminPageRoute("adminBotsNew", [], siteSettings), {
      route: "adminBotNew",
      models: [],
    });
    assert.deepEqual(adminPageRoute("adminUser", [2], siteSettings), {
      route: "adminUserPage",
      models: [2],
    });
    assert.deepEqual(adminPageRoute("adminUser.index", [2], siteSettings), {
      route: "adminUserPage",
      models: [2],
    });
    assert.deepEqual(
      adminPageRoute("adminUser.tl3Requirements", [2], siteSettings),
      { route: "adminUserTl3Requirements", models: [2] }
    );
    assert.deepEqual(adminPageRoute("adminUser.badges", [2], siteSettings), {
      route: "adminUserBadges",
      models: [2],
    });
    assert.deepEqual(
      adminPageRoute("adminUsersList.show", ["bots"], siteSettings),
      { route: "adminUsersList.show", models: ["bots"] },
      "today's list is left to the redirect, which keeps its list"
    );
    assert.deepEqual(
      adminPageRoute("adminConfig.mcp.access", [], siteSettings),
      {
        route: "adminFeatures.item.tab",
        models: ["developers", "mcp-server", "access"],
      }
    );
    assert.deepEqual(
      adminPageRoute("adminConfig.mcp.access.new", [], siteSettings),
      { route: "adminMcpAccessNew", models: [] }
    );
    assert.deepEqual(
      adminPageRoute("adminConfig.mcp.access.edit", [42], siteSettings),
      { route: "adminMcpAccessEdit", models: [42] }
    );
    assert.deepEqual(
      adminPageRoute("adminConfig.mcp.clients", [], siteSettings),
      {
        route: "adminFeatures.item.tab",
        models: ["developers", "mcp-server", "oauth-clients"],
      }
    );
    assert.deepEqual(
      adminPageRoute("adminConfig.mcp.clients.new", [], siteSettings),
      { route: "adminMcpClientNew", models: [] }
    );
    assert.deepEqual(
      adminPageRoute("adminConfig.mcp.clients.show", [8], siteSettings),
      { route: "adminMcpClient", models: [8] }
    );
    assert.deepEqual(
      adminPageRoute("adminConfig.mcp.clients.edit", [8], siteSettings),
      { route: "adminMcpClientEdit", models: [8] }
    );
    assert.deepEqual(
      adminPageRoute("adminLogs.staffActionLogs", [], siteSettings),
      { route: "adminLogs.staffActionLogs", models: [] },
      "a page without one under a tab keeps today's route"
    );
  });

  test("transitions to the page for the navigation", function (assert) {
    const calls = [];
    const router = { transitionTo: (...args) => calls.push(args) };

    transitionToAdminPage(
      router,
      { admin_new_navigation: false },
      "adminCustomizeFormTemplates.edit",
      3
    );
    transitionToAdminPage(
      router,
      { admin_new_navigation: true },
      "adminCustomizeFormTemplates.edit",
      3
    );

    assert.deepEqual(calls, [
      ["adminCustomizeFormTemplates.edit", 3],
      ["adminFormTemplateEdit", 3],
    ]);
  });

  test("knows today's route for a detail page", function (assert) {
    assert.strictEqual(todaysRoute("adminBadge"), "adminBadges.show");
    assert.strictEqual(todaysRoute("adminReport"), "adminReports.show");
    assert.strictEqual(todaysRoute("adminFeatures.item.tab"), undefined);
  });
});
