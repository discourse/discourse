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

  test("indexes admin page tabs across tabbed config screens and keeps top-level screens first on empty queries", function (assert) {
    const site = this.owner.lookup("service:site");
    site.set("category_types", [
      { id: "discussion", name: "Discussion" },
      { id: "support", name: "Support" },
    ]);

    const context = buildContext(this.owner);
    const emptyScopeResults = getSyncItems({
      query: "",
      scope: "admin",
      context,
    });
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

    const findByQuery = (query, id) =>
      getSyncItems({ query, context }).find((item) => item.id === id);

    assert.false(
      emptyScopeResults.some(
        (item) => item.id === "admin:page:admin_users_active"
      ),
      "does not crowd top-level screens with sub-tabs in empty admin slice"
    );

    assert.strictEqual(
      findByQuery(
        "categories tags",
        "admin:page:admin_content_categories_and_tags"
      )?.label,
      "Community › Content › Categories & tags"
    );
    assert.strictEqual(
      findByQuery(
        "categories tags",
        "admin:page:admin_content_categories_and_tags"
      )?.url,
      "/admin/config/content"
    );
    assert.strictEqual(
      findByQuery("sharing", "admin:page:admin_content_sharing")?.label,
      "Community › Content › Sharing"
    );
    assert.strictEqual(
      findByQuery("sharing", "admin:page:admin_content_sharing")?.url,
      "/admin/config/content/sharing"
    );
    assert.strictEqual(
      findByQuery("posts topics", "admin:page:admin_content_posts_and_topics")
        ?.url,
      "/admin/config/content/posts-and-topics"
    );
    assert.strictEqual(
      findByQuery(
        "stats thresholds",
        "admin:page:admin_content_stats_and_thresholds"
      )?.url,
      "/admin/config/content/stats-and-thresholds"
    );
    assert.strictEqual(
      findByQuery("components", "admin:page:admin_components")?.label,
      "Appearance › Themes & components › Components"
    );
    assert.strictEqual(
      findByQuery("components", "admin:page:admin_components")?.url,
      "/admin/config/customize/components"
    );
    assert.strictEqual(
      findByQuery(
        "category management settings",
        "admin:page:admin_category_management_settings"
      )?.url,
      "/admin/config/category-management/settings"
    );
    assert.strictEqual(
      findByQuery("all categories", "admin:page:admin_category_management_all")
        ?.url,
      "/admin/config/category-management/all"
    );
    assert.strictEqual(
      findByQuery(
        "support",
        "admin:page:admin_category_management_type_support"
      )?.label,
      "Community › Category management › Support"
    );
    assert.strictEqual(
      findByQuery(
        "support",
        "admin:page:admin_category_management_type_support"
      )?.url,
      "/admin/config/category-management/support"
    );
    assert.strictEqual(
      findByQuery("users settings", "admin:page:admin_users_settings")?.url,
      "/admin/users/settings"
    );
    assert.strictEqual(
      findByQuery("suspended", "admin:page:admin_users_suspended")?.url,
      "/admin/users/list/suspended"
    );
    assert.strictEqual(
      findByQuery("groups settings", "admin:page:admin_groups_settings")?.url,
      "/admin/groups/settings"
    );
    assert.strictEqual(
      findByQuery("discourse id", "admin:page:admin_login_discourse_id")?.url,
      "/admin/config/login-and-authentication/discourse-id"
    );
    assert.strictEqual(
      findByQuery("moderation flags", "admin:page:admin_moderation_flags_list")
        ?.url,
      "/admin/config/flags"
    );
    assert.strictEqual(
      findByQuery(
        "moderation settings",
        "admin:page:admin_moderation_flags_settings"
      )?.url,
      "/admin/config/flags/settings"
    );
    assert.strictEqual(
      findByQuery("server settings", "admin:page:admin_email_server_settings")
        ?.url,
      "/admin/email/server-settings"
    );
    assert.strictEqual(
      findByQuery("email html", "admin:page:admin_email_appearance_html")?.url,
      "/admin/customize/email_style/html"
    );
    assert.strictEqual(
      findByQuery("email css", "admin:page:admin_email_appearance_css")?.url,
      "/admin/customize/email_style/css"
    );
    assert.strictEqual(
      findByQuery("backups settings", "admin:page:admin_backups_settings")?.url,
      "/admin/backups/settings"
    );
    assert.strictEqual(
      findByQuery("crawlers", "admin:page:admin_embedding_crawlers")?.url,
      "/admin/customize/embedding/crawlers"
    );
    assert.strictEqual(
      findByQuery("error logs", "admin:page:admin_logs_error_logs")?.url,
      "/logs"
    );
    assert.strictEqual(
      findByQuery("users active", "admin:page:admin_users_active")?.url,
      "/admin/users/list/active",
      "includes sub-tabs in full searchable page index"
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
            setting: "share_quote_visibility",
            humanized_name: "Share quote setting",
            description: "Sharing visibility.",
            primary_area: "sharing",
          },
          {
            setting: "default_topics_per_page",
            humanized_name: "Topics setting",
            description: "Posts and topics configuration.",
            primary_area: "posts_and_topics",
          },
          {
            setting: "max_similar_results",
            humanized_name: "Thresholds setting",
            description: "Stats and thresholds setting.",
            primary_area: "stats_and_thresholds",
          },
          {
            setting: "embed_post_limit",
            humanized_name: "Embed limit setting",
            description: "Embedding setting.",
            primary_area: "embedding",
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
      byId["admin:setting:share_quote_visibility"]?.url,
      "/admin/config/content/sharing?filter=share_quote_visibility",
      "routes sharing area setting directly to Content > Sharing tab"
    );
    assert.strictEqual(
      byId["admin:setting:default_topics_per_page"]?.url,
      "/admin/config/content/posts-and-topics?filter=default_topics_per_page",
      "routes posts_and_topics setting directly to Content > Posts & topics tab"
    );
    assert.strictEqual(
      byId["admin:setting:max_similar_results"]?.url,
      "/admin/config/content/stats-and-thresholds?filter=max_similar_results",
      "routes stats_and_thresholds setting directly to Content > Stats & thresholds tab"
    );
    assert.strictEqual(
      byId["admin:setting:embed_post_limit"]?.url,
      "/admin/customize/embedding/settings?filter=embed_post_limit",
      "routes embedding setting directly to Embedding > Settings tab"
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
    assert.true(
      getSyncItems({ query: "suspended", context }).some(
        (item) => item.id === "admin:page:admin_users_suspended"
      ),
      "includes moderator-accessible user list tabs"
    );
    assert.false(
      getSyncItems({ query: "users settings", context }).some(
        (item) => item.id === "admin:page:admin_users_settings"
      ),
      "excludes admin-only Users settings tab for moderators"
    );
    assert.false(
      getSyncItems({ query: "groups settings", context }).some(
        (item) => item.id === "admin:page:admin_groups_settings"
      ),
      "excludes admin-only Groups settings tab for moderators"
    );
    assert.false(
      getSyncItems({ query: "error logs", context }).some(
        (item) => item.id === "admin:page:admin_logs_error_logs"
      ),
      "excludes admin-only error logs tab for moderators"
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
      }).some((item) => item.id === "admin:page:admin_logs_screened_emails"),
      "hides screened emails tab when moderator lacks can_see_emails"
    );
    assert.false(
      getSyncItems({ query: "screened ips", context: restrictedContext }).some(
        (item) => item.id === "admin:page:admin_logs_screened_ip_addresses"
      ),
      "hides screened IPs tab when moderator lacks can_see_ip"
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

  test("scopes admin search cache per palette open so updated catalog items appear on reopen", async function (assert) {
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
    const firstQueryA = await getAsyncItems({
      query: "initial theme",
      context: firstOpenContext,
    });
    const firstQueryB = await getAsyncItems({
      query: "theme",
      context: firstOpenContext,
    });

    assert.strictEqual(
      requestCount,
      1,
      "reuses admin search response across queries within a single open"
    );
    assert.true(
      firstQueryA.some((item) => item.label === "Initial Theme"),
      "serves first-open catalog for first query"
    );
    assert.true(
      firstQueryB.some((item) => item.label === "Initial Theme"),
      "serves first-open catalog consistently across repeat queries"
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
});
