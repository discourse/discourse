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
