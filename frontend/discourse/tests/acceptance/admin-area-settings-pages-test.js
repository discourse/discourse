import { visit } from "@ember/test-helpers";
import { test } from "qunit";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

// Each admin settings page lists the site settings of one area or category.
const SETTINGS_PAGES = [
  // parity: users.settings
  ["/admin/users/settings", { filter_area: "users" }],
  // parity: groups.settings
  ["/admin/groups/settings", { categories: "groups" }],
  // parity: badges.settings
  ["/admin/badges/settings", { filter_area: "badges" }],
  // parity: reports.settings
  ["/admin/reports/dashboard-settings", { filter_area: "reports" }],
  // parity: login.settings
  ["/admin/config/login-and-authentication", { filter_area: "login" }],
  // parity: login.authenticators
  [
    "/admin/config/login-and-authentication/authenticators",
    { filter_area: "authenticators" },
  ],
  // parity: login.discourseconnect
  [
    "/admin/config/login-and-authentication/discourseconnect",
    { filter_area: "discourseconnect" },
  ],
  // parity: email.settings
  ["/admin/email", { filter_area: "email" }],
  // parity: permalinks.settings
  ["/admin/config/permalinks/settings", { filter_area: "permalinks" }],
  // parity: embedding.settings
  ["/admin/customize/embedding/settings", { filter_area: "embedding" }],
  // parity: user-defaults.settings
  ["/admin/config/user-defaults", { filter_area: "user_defaults" }],
  // parity: localization.settings
  ["/admin/config/localization", { filter_area: "localization" }],
  // parity: developer.settings
  ["/admin/config/developer", { categories: "developer" }],
  // parity: search.settings
  ["/admin/config/search", { categories: "search" }],
  // parity: legal.settings
  ["/admin/config/legal", { filter_area: "legal" }],
  // parity: experimental.settings
  ["/admin/config/experimental", { filter_area: "experimental" }],
  // parity: rate-limits.settings
  ["/admin/config/rate-limits", { categories: "rate_limits" }],
  // parity: files.settings
  ["/admin/config/files", { categories: "files" }],
  // parity: gifs.settings
  ["/admin/config/gifs", { filter_area: "gifs" }],
  // parity: content.posts-and-topics
  [
    "/admin/config/content/posts-and-topics",
    { filter_area: "posts_and_topics" },
  ],
  // parity: content.sharing
  ["/admin/config/content/sharing", { filter_area: "sharing" }],
  // parity: content.stats-and-thresholds
  [
    "/admin/config/content/stats-and-thresholds",
    { filter_area: "stats_and_thresholds" },
  ],
  // parity: content.categories-and-tags
  ["/admin/config/content", { filter_area: "categories_and_tags" }],
  // parity: onebox.settings
  ["/admin/config/onebox", { categories: "onebox" }],
  // parity: site-admin.settings
  ["/admin/config/site-admin", { filter_area: "site_admin" }],
  // parity: trust-levels.settings
  ["/admin/config/trust-levels", { filter_area: "trust_levels" }],
  // parity: group-permissions.settings
  ["/admin/config/group-permissions", { filter_area: "group_permissions" }],
  // parity: interface.settings
  ["/admin/config/interface", { filter_area: "interface" }],
  // parity: security.settings
  ["/admin/config/security", { categories: "security" }],
  // parity: flags.settings
  ["/admin/config/flags/settings", { filter_area: "flags" }],
  // parity: spam.settings
  ["/admin/config/spam", { categories: "spam" }],
  // parity: navigation.settings
  ["/admin/config/navigation", { filter_area: "navigation" }],
  // parity: notifications.settings
  ["/admin/config/notifications", { filter_area: "notifications" }],
  // parity: mcp.settings
  ["/admin/config/mcp/settings", { filter_area: "mcp" }],
  // parity: emoji.settings
  ["/admin/config/emoji/settings", { filter_area: "emojis" }],
  // parity: analytics.settings
  ["/admin/config/analytics-and-seo", { filter_area: "analytics" }],
  // parity: api-keys.settings
  ["/admin/api/keys/settings", { filter_area: "api_keys" }],
];

acceptance("Admin | Area settings pages", function (needs) {
  let params;

  needs.user({ admin: true });
  needs.hooks.beforeEach(() => (params = null));
  needs.pretender((server, helper) => {
    server.get("/admin/config/site_settings.json", (request) => {
      params = request.queryParams;
      return helper.response({ site_settings: [] });
    });
    server.get("/admin/permalinks.json", () => helper.response([]));
    server.get("/admin/customize/embedding", () =>
      helper.response({ embedding: { id: "default", embeddable_hosts: [] } })
    );
  });

  SETTINGS_PAGES.forEach(([url, expected]) => {
    test(`${url} lists the ${Object.values(expected)[0]} settings`, async function (assert) {
      await visit(url);

      for (const [key, value] of Object.entries(expected)) {
        assert.strictEqual(params?.[key], value, key);
      }
    });
  });
});

acceptance("Admin | Links to one setting", function (needs) {
  needs.user({ admin: true });
  needs.pretender((server, helper) => {
    server.get("/admin/plugins/sorted.json", () =>
      helper.response({ id: "sorted", name: "sorted", has_settings: true })
    );
    server.get("/admin/config/site_settings.json", () =>
      helper.response({
        site_settings: ["max_links", "min_words"].map((setting) => ({
          setting,
          description: "A setting",
          type: "string",
          value: "",
          default: "",
          category: "spam",
        })),
      })
    );
  });

  ["/admin/config/spam", "/admin/plugins/sorted/settings"].forEach((url) => {
    // parity: settings.setting-link
    test(`${url} opens with only the setting its filter names`, async function (assert) {
      await visit(`${url}?filter=max_links`);

      assert.dom("[data-setting]").exists({ count: 1 });
      assert.dom("[data-setting='max_links']").exists();
    });
  });
});
