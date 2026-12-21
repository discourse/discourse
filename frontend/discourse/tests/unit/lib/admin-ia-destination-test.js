import { module, test } from "qunit";
import {
  adminTabKind,
  firstTab,
  leavesAdmin,
  opensElsewhere,
  showsInPlace,
} from "discourse/admin/lib/admin-ia-destination";
import {
  adminIaForm,
  showsSimpleForm,
} from "discourse/admin/lib/admin-ia-forms";

module("Unit | Lib | admin-ia-destination", function () {
  test("tabs with settings render in place, the rest open today's page", function (assert) {
    const item = {
      id: "moderation",
      tabs: [
        { id: "elsewhere", route: "adminUsers" },
        { id: "settings", hasSettings: true, route: "adminConfig.flags" },
        { id: "nowhere" },
      ],
    };

    assert.true(opensElsewhere(item, item.tabs[0]));
    assert.false(opensElsewhere(item, item.tabs[1]));
    assert.false(opensElsewhere(item, item.tabs[2]), "no page to open");
    assert.strictEqual(firstTab(item).id, "elsewhere");
  });

  test("an Overview tab renders in place, even with a page of its own", function (assert) {
    const item = {
      id: "mcp-server",
      tabs: [
        { id: "overview", overview: true, route: "adminConfig.mcp.index" },
      ],
    };

    assert.false(opensElsewhere(item, item.tabs[0]));
  });

  test("a tab that embeds today's page shows it in place", function (assert) {
    const item = {
      id: "badges",
      tabs: [
        { id: "badges", route: "adminBadges" },
        { id: "settings", hasSettings: true },
        { id: "elsewhere", route: "adminUsers" },
      ],
    };

    assert.true(showsInPlace(item, item.tabs[0]));
    assert.false(opensElsewhere(item, item.tabs[0]));
    assert.true(showsInPlace(item, item.tabs[1]));
    assert.false(showsInPlace(item, item.tabs[2]));
  });

  test("a tab whose page edits its settings opens that page", function (assert) {
    const item = { id: "summaries" };
    const editor = {
      id: "settings",
      hasSettings: true,
      settingsPage: true,
      route: "adminPlugins.show.discourse-ai-features.edit",
      routeModels: ["discourse-ai", "summarization"],
    };

    assert.true(opensElsewhere(item, editor));
  });

  test("a login provider's tab shows its page's settings in place", function (assert) {
    const item = { id: "single-sign-on" };
    const provider = {
      id: "oauth2",
      route: "adminConfig.login.plugin-tab",
      routeModels: ["oauth2"],
    };
    const other = {
      id: "elsewhere",
      route: "adminConfig.login.authenticators",
    };

    assert.true(
      showsInPlace(item, provider),
      "even before the tab's settings load"
    );
    assert.false(opensElsewhere(item, provider));
    assert.true(adminIaForm(item, provider).ownsSettings);
    assert.strictEqual(
      adminIaForm(item, provider),
      adminIaForm(item, { ...provider }),
      "the same page for the same provider"
    );
    assert.true(opensElsewhere(item, other));
  });

  test("a tab whose page is outside the admin says so", function (assert) {
    assert.true(leavesAdmin({ id: "error-logs", href: "/logs" }));
    assert.false(leavesAdmin({ id: "keys", href: "/admin/api/keys" }));
    assert.false(
      leavesAdmin({ id: "flags", route: "adminConfig.flags.index" })
    );
  });

  test("a tab's kind follows what it renders", function (assert) {
    const kind = (id, tab) => adminTabKind({ id, tabs: [tab] }, tab);

    assert.strictEqual(
      kind("branding", { id: "logo", hasSettings: true }),
      "simple_form"
    );
    assert.strictEqual(
      kind("moderation", {
        id: "settings",
        hasSettings: true,
        route: "adminConfig.flags",
      }),
      "link",
      "settings in place and a button to today's page"
    );
    assert.strictEqual(
      kind("moderation", { id: "elsewhere", route: "adminUsers" }),
      "ui"
    );
    assert.strictEqual(
      kind("badges", { id: "badges", route: "adminBadges" }),
      "ui",
      "an embedded page"
    );
    assert.strictEqual(
      kind("branding", { id: "fonts", hasSettings: true }),
      "form",
      "a page that edits the tab's settings"
    );
    assert.strictEqual(
      kind("interface-and-layout", {
        id: "welcome-banner",
        hasSettings: true,
        route: "adminConfig.adminWelcomeBanner",
      }),
      "form",
      "a purpose-built form"
    );
    assert.strictEqual(
      kind("mcp-server", { id: "overview", overview: true }),
      "overview"
    );
    assert.strictEqual(kind("invites", { id: "invites", stub: true }), "stub");
  });

  test("tabs without a purpose-built form are simple forms", function (assert) {
    assert.true(showsSimpleForm({ id: "branding" }, { id: "logo" }));
    assert.true(
      showsSimpleForm({ id: "backups" }, { id: "backups" }),
      "under an embedded page that lists things"
    );
    assert.true(
      showsSimpleForm({ id: "mcp-server" }, { id: "overview", overview: true }),
      "under an Overview"
    );
    assert.false(
      showsSimpleForm({ id: "interface-and-layout" }, { id: "welcome-banner" }),
      "a purpose-built form keeps today's list under it"
    );
    assert.false(showsSimpleForm({ id: "branding" }, { id: "fonts" }));
    assert.false(
      showsSimpleForm(
        { id: "login-and-authentication" },
        {
          id: "github",
          route: "adminConfig.login.plugin-tab",
          routeModels: ["github"],
        }
      ),
      "a login provider's settings form"
    );
  });
});
