import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import sinon from "sinon";
import {
  registerAdminPluginConfigNav,
  resetAdminPluginConfigNav,
} from "discourse/lib/admin-plugin-config-nav";
import PreloadStore from "discourse/lib/preload-store";
import {
  addAdminSidebarSectionLink,
  clearAdditionalAdminSidebarSectionLinks,
} from "discourse/lib/sidebar/admin-sidebar";
import {
  buildContext,
  getAsyncItems,
  getSyncItems,
} from "discourse/static/command-center/engine";
import { resetAdminProviderCache } from "discourse/static/command-center/providers/admin-provider";
import adminSearchFixtures from "discourse/tests/fixtures/admin-search-fixtures";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import {
  logIn,
  updateCurrentUser,
} from "discourse/tests/helpers/qunit-helpers";

function fabricateVisiblePlugins() {
  return [
    {
      name: "chat",
      humanized_name: "Chat",
      enabled: true,
      description: "Real-time chat channels and direct messages",
      admin_route: {
        auto_generated: false,
        full_location: "adminPlugins.show",
        label: "chat.admin.title",
        location: "chat",
        use_new_show_route: true,
      },
    },
    {
      name: "discourse-new-features-feeds",
      humanized_name: "New features feeds",
      enabled: true,
      description: "Create feeds for new feature notices",
      admin_route: {
        auto_generated: false,
        full_location: "adminPlugins.show",
        label: "new_feature_feeds.sidebar_plugin_name",
        location: "discourse-new-features-feeds",
        use_new_show_route: true,
      },
    },
    {
      name: "discourse-calendar",
      humanized_name: "Calendar",
      enabled: true,
      description: "Dynamic calendar with events in topics",
      admin_route: {
        auto_generated: false,
        full_location: "adminPlugins.index",
        label: "admin.calendar",
        location: "index",
        use_new_show_route: false,
      },
    },
    {
      name: "disabled-plugin",
      humanized_name: "Disabled Plugin",
      enabled: false,
      description: "Should not appear when disabled",
      admin_route: {
        auto_generated: true,
        full_location: "adminPlugins.show",
        location: "disabled-plugin",
        use_new_show_route: true,
      },
    },
    {
      name: "badplugin",
      humanized_name: "Badplugin",
      enabled: true,
      description: "Invalid route plugin",
      admin_route: {
        auto_generated: true,
        full_location: "somemesseduproute",
        location: "blahblahnogood",
        use_new_show_route: true,
      },
    },
  ];
}

module("Unit | Lib | command-center-admin-provider", function (hooks) {
  setupTest(hooks);

  let previousVisiblePlugins;

  hooks.beforeEach(function () {
    pretender.get("/u/search/users", () => response({ users: [], groups: [] }));
    previousVisiblePlugins = PreloadStore.get("visiblePlugins");
    PreloadStore.store("visiblePlugins", []);
    resetAdminProviderCache();
    clearAdditionalAdminSidebarSectionLinks();
    resetAdminPluginConfigNav();
    logIn(this.owner);
    updateCurrentUser({ id: 1, admin: true, moderator: false });
  });

  hooks.afterEach(function () {
    PreloadStore.store("visiblePlugins", previousVisiblePlugins);
    this.owner.lookup("service:session")?.set("safe_mode", undefined);
    resetAdminProviderCache();
    clearAdditionalAdminSidebarSectionLinks();
    resetAdminPluginConfigNav();
  });

  test("operates standalone without invoking AdminSearchDataSource", async function (assert) {
    pretender.get("/admin/search/all.json", () =>
      response(adminSearchFixtures["/admin/search/all.json"])
    );

    const adminSearchDataSource = this.owner.lookup(
      "service:admin-search-data-source"
    );
    const buildMapSpy = sinon.spy(adminSearchDataSource, "buildMap");
    const context = buildContext(this.owner);

    const syncResults = getSyncItems({ query: "backups", context });
    const asyncResults = await getAsyncItems({ query: "logins", context });

    assert.false(
      buildMapSpy.called,
      "never calls AdminSearchDataSource#buildMap"
    );
    assert.false(
      adminSearchDataSource._mapCached,
      "leaves AdminSearchDataSource uncached"
    );
    assert.true(
      syncResults.some((item) => item.id === "admin:page:admin_backups"),
      "still returns admin pages independently"
    );
    assert.true(
      asyncResults.some((item) => item.id === "admin:report:admin_logins"),
      "still returns admin reports independently"
    );
  });

  test("indexes 1st-level, 2nd-level, and 3rd-level admin sidebar screens with keywords and descriptions", function (assert) {
    const context = buildContext(this.owner);
    const allPages = getSyncItems({
      query: "",
      scope: "admin",
      context,
    });
    assert.strictEqual(allPages[0]?.id, "admin:page:admin_home");
    assert.strictEqual(allPages[0]?.url, "/admin");
    assert.strictEqual(allPages[0]?.label, "Dashboard");

    const flagsMatches = getSyncItems({ query: "illegal", context });
    const flagsPage = flagsMatches.find(
      (item) => item.id === "admin:page:admin_moderation_flags"
    );
    assert.strictEqual(
      flagsPage?.label,
      "Community › Moderation",
      "formats 2nd-level admin page label and matches translated keywords"
    );
    assert.strictEqual(flagsPage?.url, "/admin/config/flags");

    const logsMatches = getSyncItems({ query: "backup logs", context });
    const logsPage = logsMatches.find(
      (item) => item.id === "admin:page:admin_backups_logs"
    );
    assert.strictEqual(
      logsPage?.label,
      "Advanced › Backups › Logs",
      "formats 3rd-level nested admin page label"
    );
    assert.strictEqual(logsPage?.url, "/admin/backups/logs");
    assert.true(
      Boolean(logsPage?.subtitle),
      "populates subtitle from resolved header description"
    );
  });

  test("includes dynamic, conditional, plugin, and custom admin sidebar screens", function (assert) {
    PreloadStore.store("visiblePlugins", fabricateVisiblePlugins());
    registerAdminPluginConfigNav("discourse-new-features-feeds", [
      {
        label: "settings",
        route: "adminPlugins.show.settings",
        description: "Configure feed settings",
      },
    ]);
    addAdminSidebarSectionLink("reports", {
      name: "custom_insights",
      href: "/admin/custom-insights",
      text: "Custom insights report",
      icon: "chart-line",
    });

    const siteSettings = this.owner.lookup("service:site-settings");
    siteSettings.enable_form_templates = true;
    siteSettings.enable_gifs = true;

    const site = this.owner.lookup("service:site");
    site.set("admin_config_login_routes", ["custom-auth"]);

    const context = buildContext(this.owner);

    assert.true(
      getSyncItems({ query: "upcoming", context }).some(
        (item) =>
          item.id === "admin:page:admin_upcoming_changes" &&
          item.url === "/admin/config/upcoming-changes"
      ),
      "includes admin_upcoming_changes"
    );
    assert.true(
      getSyncItems({ query: "form templates", context }).some(
        (item) => item.id === "admin:page:admin_customize_form_templates"
      ),
      "includes conditional form templates when enabled"
    );
    assert.true(
      getSyncItems({ query: "gifs", context }).some(
        (item) =>
          item.id === "admin:page:admin_gifs" &&
          item.url === "/admin/config/gifs"
      ),
      "includes conditional GIFs config page when enabled"
    );
    assert.true(
      getSyncItems({ query: "custom-auth", context }).some(
        (item) =>
          item.id === "admin:page:admin_login_custom-auth" &&
          item.url === "/admin/config/login-and-authentication/custom-auth"
      ),
      "includes site.admin_config_login_routes sub-pages"
    );
    assert.true(
      getSyncItems({ query: "new features feeds", context }).some(
        (item) =>
          item.id === "admin:page:admin_plugin_discourse-new-features-feeds" &&
          item.url === "/admin/plugins/discourse-new-features-feeds"
      ),
      "includes valid enabled plugin admin route"
    );
    assert.true(
      getSyncItems({ query: "Configure feed settings", context }).some(
        (item) =>
          item.url === "/admin/plugins/discourse-new-features-feeds/settings"
      ),
      "includes plugin config nav sub-pages"
    );
    assert.false(
      getSyncItems({ query: "disabled-plugin", context }).some(
        (item) => item.id === "admin:page:admin_plugin_disabled-plugin"
      ),
      "excludes disabled plugins"
    );
    assert.false(
      getSyncItems({ query: "badplugin", context }).some(
        (item) => item.id === "admin:page:admin_plugin_blahblahnogood"
      ),
      "excludes plugins with invalid routes"
    );
    assert.true(
      getSyncItems({ query: "disabled-plugin", context }).some(
        (item) => item.id === "admin:page:admin_installed_plugins"
      ),
      "includes visible plugin names as keywords on Installed Plugins"
    );
    assert.true(
      getSyncItems({ query: "Custom insights", context }).some(
        (item) =>
          item.id === "admin:page:admin_additional_reports_custom_insights" &&
          item.url === "/admin/custom-insights"
      ),
      "includes custom links from addAdminSidebarSectionLink"
    );

    siteSettings.enable_form_templates = false;
    siteSettings.enable_gifs = false;
    this.owner.lookup("service:session").set("safe_mode", "no_plugins");
    const safeModeContext = buildContext(this.owner);

    assert.false(
      getSyncItems({
        query: "form templates",
        context: safeModeContext,
      }).some(
        (item) => item.id === "admin:page:admin_customize_form_templates"
      ),
      "omits form templates when setting is disabled"
    );
    assert.false(
      getSyncItems({
        query: "new features feeds",
        context: safeModeContext,
      }).some(
        (item) =>
          item.id === "admin:page:admin_plugin_discourse-new-features-feeds"
      ),
      "omits plugin admin routes in safe mode"
    );
    assert.false(
      getSyncItems({
        query: "custom-auth",
        context: safeModeContext,
      }).some((item) => item.id === "admin:page:admin_login_custom-auth"),
      "omits login plugin tabs in safe mode"
    );
  });

  test("resolves setting URLs across plugin routes, areas, multi-tabbed areas, categories, and fallback", async function (assert) {
    PreloadStore.store("visiblePlugins", fabricateVisiblePlugins());
    pretender.get("/admin/search/all.json", () =>
      response({
        settings: [
          {
            setting: "chat_enabled",
            humanized_name: "Chat enabled",
            description: "Enable <b>chat</b> for members.",
            plugin: "chat",
          },
          {
            setting: "calendar_enabled",
            humanized_name: "Calendar enabled",
            description: "Enable calendar.",
            plugin: "discourse-calendar",
          },
          {
            setting: "title",
            humanized_name: "Title",
            description: "The name of this site.",
            category: "required",
            primary_area: "about",
          },
          {
            setting: "allow_flagging",
            humanized_name: "Allow flagging",
            description: "Allow users to flag posts.",
            primary_area: "flags",
          },
          {
            setting: "min_post_length",
            humanized_name: "Min post length",
            description: "Minimum post length.",
            category: "security",
          },
          {
            setting: "unmapped_setting",
            humanized_name: "Unmapped setting",
            description: "Fallback setting.",
            category: "uncategorized_area",
          },
        ],
        themes_and_components: [],
        reports: [],
        upcoming_changes: [],
      })
    );

    const context = buildContext(this.owner);
    const results = await getAsyncItems({
      query: "setting",
      scope: "admin",
      context,
    });

    const byId = Object.fromEntries(results.map((item) => [item.id, item]));

    assert.strictEqual(
      byId["admin:setting:chat_enabled"]?.url,
      "/admin/plugins/chat/settings?filter=chat_enabled",
      "routes plugin setting with use_new_show_route to plugin settings route"
    );
    assert.strictEqual(
      byId["admin:setting:chat_enabled"]?.subtitle,
      "Enable chat for members.",
      "strips HTML tags from setting description"
    );
    assert.strictEqual(
      byId["admin:setting:calendar_enabled"]?.url,
      "/admin/site_settings/category/discourse_calendar?filter=calendar_enabled",
      "routes legacy plugin setting to underscored category filter"
    );
    assert.strictEqual(
      byId["admin:setting:title"]?.label,
      "About your site › Title",
      "prepends area context to setting label"
    );
    assert.strictEqual(
      byId["admin:setting:title"]?.url,
      "/admin/config/about?filter=title",
      "routes primary area setting to config area URL"
    );
    assert.strictEqual(
      byId["admin:setting:allow_flagging"]?.url,
      "/admin/config/flags/settings?filter=allow_flagging",
      "appends /settings suffix for multi-tabbed primary areas"
    );
    assert.strictEqual(
      byId["admin:setting:min_post_length"]?.url,
      "/admin/config/security?filter=min_post_length",
      "routes category-only setting to category config page"
    );
    assert.strictEqual(
      byId["admin:setting:unmapped_setting"]?.url,
      "/admin/site_settings/category/all_results?filter=unmapped_setting",
      "falls back to all_results filter when unmapped"
    );
    assert.strictEqual(
      byId["admin:setting:title"]?.group,
      "admin_settings",
      "groups site settings under admin_settings"
    );
  });

  test("formats reports, themes, theme components, and upcoming changes", async function (assert) {
    pretender.get("/admin/search/all.json", () =>
      response({
        settings: [],
        themes_and_components: [
          {
            id: 10,
            name: "Horizon",
            description: "Modern <i>theme</i>.",
            component: false,
          },
          {
            id: 59,
            name: "Clickable Topic",
            description: "Makes topic rows clickable.",
            component: true,
          },
        ],
        reports: [
          {
            type: "admin_logins",
            title: "Admin Logins",
            description: "List of <a href='/x'>admin</a> login times.",
          },
        ],
        upcoming_changes:
          adminSearchFixtures["/admin/search/all.json"].upcoming_changes,
      })
    );

    const context = buildContext(this.owner);

    const reportItems = await getAsyncItems({ query: "logins", context });
    assert.deepEqual(
      reportItems.find((item) => item.id === "admin:report:admin_logins")
        ?.subtitle,
      "List of admin login times.",
      "strips HTML from report descriptions"
    );
    assert.strictEqual(
      reportItems.find((item) => item.id === "admin:report:admin_logins")?.url,
      "/admin/reports/admin_logins"
    );

    const themeItems = await getAsyncItems({ query: "horizon", context });
    const theme = themeItems.find((item) => item.id === "admin:theme:10");
    assert.strictEqual(theme?.icon, "paintbrush");
    assert.strictEqual(theme?.url, "/admin/customize/themes/10");
    assert.strictEqual(theme?.subtitle, "Theme · Modern theme.");

    const componentItems = await getAsyncItems({
      query: "clickable",
      context,
    });
    const component = componentItems.find(
      (item) => item.id === "admin:component:59"
    );
    assert.strictEqual(component?.icon, "puzzle-piece");
    assert.strictEqual(component?.url, "/admin/customize/components/59");

    const upcomingItems = await getAsyncItems({
      query: "upload debug",
      context,
    });
    const upcoming = upcomingItems.find(
      (item) => item.id === "admin:upcoming_change:enable_upload_debug_mode"
    );
    assert.strictEqual(upcoming?.icon, "flask");
    assert.strictEqual(
      upcoming?.url,
      "/admin/config/upcoming-changes?changeNamesFilter=enable_upload_debug_mode"
    );
  });

  test("filters sidebar screens for moderators and avoids async admin search", async function (assert) {
    let adminSearchCalled = false;
    pretender.get("/admin/search/all.json", () => {
      adminSearchCalled = true;
      return response(403, {});
    });

    updateCurrentUser({ id: 2, admin: false, moderator: true });
    const context = buildContext(this.owner);

    assert.true(
      getSyncItems({ query: "watched", context }).some(
        (item) => item.id === "admin:page:admin_watched_words"
      ),
      "includes moderator-accessible sidebar pages synchronously"
    );
    assert.true(
      getSyncItems({ query: "screened emails", context }).some(
        (item) => item.id === "admin:page:admin_logs_screened_emails"
      ),
      "includes staff-accessible log sub-pages for moderators"
    );
    assert.false(
      getSyncItems({ query: "backups", context }).some(
        (item) => item.id === "admin:page:admin_backups"
      ),
      "excludes admin-only pages for moderators"
    );
    assert.false(
      getSyncItems({ query: "reports settings", context }).some(
        (item) => item.id === "admin:page:admin_reports_settings"
      ),
      "excludes admin-only settings sub-pages for moderators"
    );

    const asyncResults = await getAsyncItems({ query: "logins", context });
    assert.false(
      adminSearchCalled,
      "never requests /admin/search/all.json for moderators"
    );
    assert.false(
      asyncResults.some(
        (item) =>
          item.group === "reports" ||
          item.group === "admin" ||
          item.group === "admin_settings"
      ),
      "returns no admin-only async items for moderators"
    );
  });

  test("avoids scattered subsequence noise for short acronyms like mcp", async function (assert) {
    pretender.get("/admin/search/all.json", () =>
      response({
        settings: [
          {
            setting: "max_characters_setting",
            humanized_name: "Post limit",
            description: "Maximum characters per post",
            keywords: [],
            category: "posting",
          },
        ],
        themes_and_components: [],
        reports: [
          {
            type: "user_to_user_messages",
            title: "Messages chart",
            description: "Measures chat posts across groups",
          },
        ],
        upcoming_changes: [],
      })
    );

    const context = buildContext(this.owner);
    const syncMcp = getSyncItems({ query: "mcp", context });
    const asyncMcp = await getAsyncItems({ query: "mcp", context });

    assert.true(
      syncMcp.some((item) => item.id === "admin:page:admin_mcp"),
      "finds the MCP admin screen"
    );
    assert.false(
      asyncMcp.some(
        (item) => item.id === "admin:setting:max_characters_setting"
      ),
      "does not false-match setting descriptions on scattered m-c-p letters"
    );
    assert.false(
      asyncMcp.some((item) => item.id === "admin:report:user_to_user_messages"),
      "does not false-match report descriptions on scattered m-c-p letters"
    );
  });
});
