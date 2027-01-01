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
  preloadProviders,
} from "discourse/static/command-center/engine";
import { resetAdminProviderCache } from "discourse/static/command-center/providers/admin-provider";
import adminSearchFixtures from "discourse/tests/fixtures/admin-search-fixtures";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import {
  logIn,
  updateCurrentUser,
} from "discourse/tests/helpers/qunit-helpers";
import I18n from "discourse-i18n";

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
    assert.strictEqual(
      adminSearchDataSource.pageDataSourceItems.length,
      0,
      "leaves AdminSearchDataSource unpopulated"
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

  // parity: logs.error-logs.link
  test("indexes admin sidebar screens and config tabs while keeping root screens first", function (assert) {
    this.owner.lookup("service:site").set("category_types", [
      { id: "discussion", name: "Discussion" },
      { id: "support", name: "Support" },
    ]);

    const context = buildContext(this.owner);
    const emptyScopeResults = getSyncItems({
      query: "",
      scope: "admin",
      context,
    });
    assert.strictEqual(emptyScopeResults[0]?.id, "admin:page:admin_home");
    assert.strictEqual(emptyScopeResults[0]?.url, "/admin");
    assert.strictEqual(emptyScopeResults[0]?.label, "Dashboard");
    assert.deepEqual(
      emptyScopeResults.slice(0, 4).map((item) => item.id),
      [
        "admin:page:admin_home",
        "admin:page:admin_users",
        "admin:page:admin_groups",
        "admin:page:admin_all_site_settings",
      ],
      "keeps root sidebar screens ahead of 3rd-level page tabs on empty queries"
    );
    assert.false(
      emptyScopeResults.some(
        (item) => item.id === "admin:page:admin_users_active"
      ),
      "does not crowd top-level screens with sub-tabs in empty admin slice"
    );

    const findByQuery = (query, id) =>
      getSyncItems({ query, context }).find((item) => item.id === id);

    const logsPage = findByQuery(
      "backup logs",
      "admin:page:admin_backups_logs"
    );
    assert.true(
      Boolean(logsPage?.subtitle),
      "populates subtitle from resolved header description"
    );
    assert.notStrictEqual(
      findByQuery("mcp", "admin:page:admin_mcp"),
      undefined,
      "finds the MCP admin screen"
    );

    for (const [query, id, expectedUrl] of [
      ["illegal", "admin:page:admin_moderation_flags", "/admin/config/flags"],
      ["backup logs", "admin:page:admin_backups_logs", "/admin/backups/logs"],
      [
        "sharing",
        "admin:page:admin_content_sharing",
        "/admin/config/content/sharing",
      ],
      [
        "components",
        "admin:page:admin_components",
        "/admin/config/customize/components",
      ],
      [
        "support",
        "admin:page:admin_category_management_type_support",
        "/admin/config/category-management/support",
      ],
      ["error logs", "admin:page:admin_logs_error_logs", "/logs"],
      [
        "users active",
        "admin:page:admin_users_active",
        "/admin/users/list/active",
      ],
    ]) {
      assert.strictEqual(
        findByQuery(query, id)?.url,
        expectedUrl,
        `${id} resolves expected URL`
      );
    }

    for (const [query, id, expectedLabel] of [
      [
        "illegal",
        "admin:page:admin_moderation_flags",
        "Community › Moderation",
      ],
      [
        "backup logs",
        "admin:page:admin_backups_logs",
        "Advanced › Backups › Logs",
      ],
      [
        "sharing",
        "admin:page:admin_content_sharing",
        "Community › Content › Sharing",
      ],
      [
        "components",
        "admin:page:admin_components",
        "Appearance › Themes & components › Components",
      ],
      [
        "support",
        "admin:page:admin_category_management_type_support",
        "Community › Category management › Support",
      ],
    ]) {
      assert.strictEqual(
        findByQuery(query, id)?.label,
        expectedLabel,
        `${id} resolves expected label`
      );
    }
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
    this.owner
      .lookup("service:site")
      .set("admin_config_login_routes", ["custom-auth"]);

    const context = buildContext(this.owner);
    const findMatch = (query, id, customContext = context) =>
      getSyncItems({ query, context: customContext }).find(
        (item) => item.id === id
      );

    for (const [query, id] of [
      ["form templates", "admin:page:admin_customize_form_templates"],
      ["disabled-plugin", "admin:page:admin_installed_plugins"],
    ]) {
      assert.notStrictEqual(findMatch(query, id), undefined, `includes ${id}`);
    }

    for (const [query, id, expectedUrl] of [
      [
        "upcoming",
        "admin:page:admin_upcoming_changes",
        "/admin/config/upcoming-changes",
      ],
      ["gifs", "admin:page:admin_gifs", "/admin/config/gifs"],
      [
        "custom-auth",
        "admin:page:admin_login_custom-auth",
        "/admin/config/login-and-authentication/custom-auth",
      ],
      [
        "new features feeds",
        "admin:page:admin_plugin_discourse-new-features-feeds",
        "/admin/plugins/discourse-new-features-feeds",
      ],
      [
        "Custom insights",
        "admin:page:admin_additional_reports_custom_insights",
        "/admin/custom-insights",
      ],
    ]) {
      assert.strictEqual(
        findMatch(query, id)?.url,
        expectedUrl,
        `${id} preserves expected route`
      );
    }

    assert.true(
      getSyncItems({ query: "Configure feed settings", context }).some(
        (item) =>
          item.url === "/admin/plugins/discourse-new-features-feeds/settings"
      ),
      "includes plugin config nav sub-pages"
    );
    assert.strictEqual(
      findMatch("disabled-plugin", "admin:page:admin_plugin_disabled-plugin"),
      undefined,
      "excludes disabled plugins"
    );
    assert.strictEqual(
      findMatch("badplugin", "admin:page:admin_plugin_blahblahnogood"),
      undefined,
      "excludes plugins with invalid routes"
    );

    siteSettings.enable_form_templates = false;
    siteSettings.enable_gifs = false;
    this.owner.lookup("service:session").set("safe_mode", "no_plugins");
    const safeModeContext = buildContext(this.owner);

    for (const [query, id] of [
      ["form templates", "admin:page:admin_customize_form_templates"],
      [
        "new features feeds",
        "admin:page:admin_plugin_discourse-new-features-feeds",
      ],
      ["custom-auth", "admin:page:admin_login_custom-auth"],
    ]) {
      assert.strictEqual(
        findMatch(query, id, safeModeContext),
        undefined,
        `omits ${id} when disabled or in safe mode`
      );
    }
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

    const results = await getAsyncItems({
      query: "setting",
      scope: "admin",
      context: buildContext(this.owner),
    });
    const byId = Object.fromEntries(results.map((item) => [item.id, item]));

    for (const [id, expectedUrl, message] of [
      [
        "admin:setting:chat_enabled",
        "/admin/plugins/chat/settings?filter=chat_enabled",
        "plugin show route",
      ],
      [
        "admin:setting:calendar_enabled",
        "/admin/site_settings/category/discourse_calendar?filter=calendar_enabled",
        "legacy plugin category filter",
      ],
      [
        "admin:setting:title",
        "/admin/config/about?filter=title",
        "primary area config URL",
      ],
      [
        "admin:setting:allow_flagging",
        "/admin/config/flags/settings?filter=allow_flagging",
        "multi-tabbed area /settings suffix",
      ],
      [
        "admin:setting:min_post_length",
        "/admin/config/security?filter=min_post_length",
        "category-only config page",
      ],
      [
        "admin:setting:unmapped_setting",
        "/admin/site_settings/category/all_results?filter=unmapped_setting",
        "all_results fallback",
      ],
    ]) {
      assert.strictEqual(byId[id]?.url, expectedUrl, message);
    }

    assert.strictEqual(
      byId["admin:setting:chat_enabled"]?.subtitle,
      "Enable chat for members.",
      "strips HTML tags from setting description"
    );
    assert.strictEqual(
      byId["admin:setting:title"]?.label,
      "About your site › Title",
      "prepends area context to setting label"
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
    const report = (await getAsyncItems({ query: "logins", context })).find(
      (item) => item.id === "admin:report:admin_logins"
    );
    assert.strictEqual(report?.subtitle, "List of admin login times.");
    assert.strictEqual(report?.url, "/admin/reports/admin_logins");

    const theme = (await getAsyncItems({ query: "horizon", context })).find(
      (item) => item.id === "admin:theme:10"
    );
    assert.strictEqual(theme?.icon, "paintbrush");
    assert.strictEqual(theme?.url, "/admin/customize/themes/10");
    assert.strictEqual(theme?.subtitle, "Theme · Modern theme.");

    const component = (
      await getAsyncItems({ query: "clickable", context })
    ).find((item) => item.id === "admin:component:59");
    assert.strictEqual(component?.icon, "puzzle-piece");
    assert.strictEqual(component?.url, "/admin/customize/components/59");

    const upcoming = (
      await getAsyncItems({ query: "upload debug", context })
    ).find(
      (item) => item.id === "admin:upcoming_change:enable_upload_debug_mode"
    );
    assert.strictEqual(upcoming?.icon, "flask");
    assert.strictEqual(
      upcoming?.url,
      "/admin/config/upcoming-changes?changeNamesFilter=enable_upload_debug_mode"
    );
  });

  test("filters sidebar screens for moderators and regular users and avoids async admin search", async function (assert) {
    let adminSearchCalled = false;
    pretender.get("/admin/search/all.json", () => {
      adminSearchCalled = true;
      return response(403, {});
    });

    updateCurrentUser({ id: 2, admin: false, moderator: true });
    const moderatorContext = buildContext(this.owner);

    for (const [query, id] of [
      ["watched", "admin:page:admin_watched_words"],
      ["screened emails", "admin:page:admin_logs_screened_emails"],
      ["suspended", "admin:page:admin_users_suspended"],
    ]) {
      assert.true(
        getSyncItems({ query, context: moderatorContext }).some(
          (item) => item.id === id
        ),
        `includes ${id} for moderators`
      );
    }

    for (const [query, id] of [
      ["users settings", "admin:page:admin_users_settings"],
      ["groups settings", "admin:page:admin_groups_settings"],
      ["error logs", "admin:page:admin_logs_error_logs"],
      ["backups", "admin:page:admin_backups"],
      ["reports settings", "admin:page:admin_reports_settings"],
    ]) {
      assert.false(
        getSyncItems({ query, context: moderatorContext }).some(
          (item) => item.id === id
        ),
        `excludes admin-only ${id} for moderators`
      );
    }

    await preloadProviders(moderatorContext);
    const modAsync = await getAsyncItems({
      query: "logins",
      context: moderatorContext,
    });
    assert.false(
      adminSearchCalled,
      "never requests /admin/search/all.json for moderators"
    );
    assert.false(
      modAsync.some(
        (item) =>
          item.group === "reports" ||
          item.group === "admin" ||
          item.group === "admin_settings"
      )
    );

    updateCurrentUser({
      id: 2,
      admin: false,
      moderator: true,
      can_see_emails: false,
      can_see_ip: false,
    });
    const restrictedContext = buildContext(this.owner);
    assert.false(
      getSyncItems({
        query: "screened emails",
        context: restrictedContext,
      }).some((item) => item.id === "admin:page:admin_logs_screened_emails")
    );
    assert.false(
      getSyncItems({ query: "screened ips", context: restrictedContext }).some(
        (item) => item.id === "admin:page:admin_logs_screened_ip_addresses"
      )
    );

    resetAdminProviderCache();
    updateCurrentUser({ id: 3, admin: false, moderator: false });
    const userContext = buildContext(this.owner);
    await preloadProviders(userContext);
    const userAsync = await getAsyncItems({
      query: "logins",
      context: userContext,
    });
    assert.false(
      adminSearchCalled,
      "never requests /admin/search/all.json for regular users"
    );
    assert.false(
      userAsync.some(
        (item) =>
          item.group === "reports" ||
          item.group === "admin" ||
          item.group === "admin_settings"
      ),
      "returns no admin items for regular users"
    );
  });

  test("scopes admin search cache per palette open and serves preloaded catalog synchronously", async function (assert) {
    let requestCount = 0;
    pretender.get("/admin/search/all.json", () => {
      requestCount++;
      return response({
        settings: [],
        themes_and_components: [
          {
            id: requestCount,
            name: requestCount === 1 ? "Initial Theme" : "Fresh Theme",
            description: "Theme description",
            component: false,
          },
        ],
        reports: [],
        upcoming_changes: [],
      });
    });

    const firstOpenContext = buildContext(this.owner);
    assert.false(
      getSyncItems({
        query: "initial theme",
        context: firstOpenContext,
      }).some((item) => item.label === "Initial Theme"),
      "does not include uncached catalog items before preload finishes"
    );

    await preloadProviders(firstOpenContext);
    assert.strictEqual(requestCount, 1, "preloads admin catalog once on open");
    assert.true(
      getSyncItems({
        query: "initial theme",
        context: firstOpenContext,
      }).some((item) => item.label === "Initial Theme"),
      "serves preloaded catalog synchronously on subsequent sync evaluations"
    );

    const asyncFirst = await getAsyncItems({
      query: "theme",
      context: firstOpenContext,
    });
    assert.strictEqual(
      requestCount,
      1,
      "reuses admin search response across queries within a single open"
    );
    assert.true(
      asyncFirst.some((item) => item.label === "Initial Theme"),
      "serves first-open catalog consistently across async queries"
    );

    const secondOpenContext = buildContext(this.owner);
    const reopenedResults = await getAsyncItems({
      query: "fresh theme",
      context: secondOpenContext,
    });
    assert.strictEqual(
      requestCount,
      2,
      "fetches fresh admin search catalog when palette reopens"
    );
    assert.true(
      reopenedResults.some((item) => item.label === "Fresh Theme"),
      "surfaces newly added themes on next palette open"
    );
  });

  test("falls back across locales for admin page metadata and setting area prefixes", async function (assert) {
    pretender.get("/admin/search/all.json", () =>
      response(adminSearchFixtures["/admin/search/all.json"])
    );

    const previousLocale = I18n.locale;
    const hadEnGb = Object.hasOwn(I18n.translations, "en_GB");
    const previousEnGb = I18n.translations.en_GB;

    try {
      I18n.locale = "en_GB";
      I18n.translations.en_GB = { js: {} };

      const context = buildContext(this.owner);
      const flagsPage = getSyncItems({ query: "illegal", context }).find(
        (item) => item.id === "admin:page:admin_moderation_flags"
      );
      assert.strictEqual(
        flagsPage?.url,
        "/admin/config/flags",
        "resolves keyword-matched admin page across fallback locales"
      );
      assert.notStrictEqual(
        flagsPage?.subtitle,
        "Admin page",
        "resolves header description subtitle across fallback locales"
      );

      const titleSetting = (
        await getAsyncItems({ query: "title", scope: "admin", context })
      ).find((item) => item.id === "admin:setting:title");
      assert.strictEqual(
        titleSetting?.label,
        "About your site › Title",
        "resolves setting area label prefix across fallback locales"
      );
    } finally {
      I18n.locale = previousLocale;
      if (hadEnGb) {
        I18n.translations.en_GB = previousEnGb;
      } else {
        delete I18n.translations.en_GB;
      }
    }
  });
});
