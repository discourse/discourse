import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import { resetAdminPluginConfigNav } from "discourse/lib/admin-plugin-config-nav";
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
import { i18n } from "discourse-i18n";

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

  test("lists the features and the sidebar's Other pages", async function (assert) {
    PreloadStore.store("visiblePlugins", fabricateVisiblePlugins());
    addAdminSidebarSectionLink("plugins", {
      name: "custom",
      href: "/admin/custom",
      text: "Custom page",
    });
    const context = buildContext(this.owner);
    await preloadProviders(context);

    const ids = (query) =>
      getSyncItems({ query, scope: "admin", context }).map((item) => item.id);

    assert.true(ids("backups").includes("admin:feature:advanced/backups"));
    assert.true(
      ids("feeds").includes(
        "admin:page:admin_plugin_discourse-new-features-feeds"
      ),
      "a plugin admin page no feature covers"
    );
    assert.true(
      ids("custom page").includes("admin:page:admin_additional_plugins_custom"),
      "a link a plugin added to the sidebar"
    );
    assert.false(
      ids("plugin").some((id) => /disabled-plugin|badplugin/.test(id)),
      "no disabled or broken plugin pages"
    );
  });

  test("lists no admin pages before the features load", function (assert) {
    const context = buildContext(this.owner);

    assert.false(
      getSyncItems({ query: "backups", context }).some((item) =>
        item.id.startsWith("admin:page:")
      )
    );
  });

  test("names settings by their home and opens them in All settings", async function (assert) {
    pretender.get("/admin/search/all.json", () =>
      response({
        ...adminSearchFixtures["/admin/search/all.json"],
        settings: [
          ...adminSearchFixtures["/admin/search/all.json"].settings,
          { setting: "homeless_plugin_setting", plugin: "homeless" },
        ],
      })
    );
    const context = buildContext(this.owner);
    await preloadProviders(context);

    const title = (
      await getAsyncItems({ query: "title", scope: "admin", context })
    ).find((item) => item.id === "admin:setting:title");
    assert.true(title.label.endsWith(" › Title"), title.label);
    assert.strictEqual(title.url, "/admin/all-settings?filter=title");

    const homeless = (
      await getAsyncItems({ query: "homeless", scope: "admin", context })
    ).find((item) => item.id === "admin:setting:homeless_plugin_setting");
    assert.strictEqual(
      homeless.label,
      `${i18n("admin.plugins.title")} › homeless_plugin_setting`
    );
  });

  // parity: search.social-logins
  // parity: search.discourseconnect
  test("login and DiscourseConnect settings open in All settings too", async function (assert) {
    const fixture = adminSearchFixtures["/admin/search/all.json"];
    pretender.get("/admin/search/all.json", () =>
      response({
        ...fixture,
        settings: [
          ...fixture.settings,
          {
            setting: "enable_google_oauth2_logins",
            humanized_name: "Enable google oauth2 logins",
            keywords: [],
            category: "login",
            primary_area: "authenticators",
          },
          {
            setting: "enable_discourse_connect",
            humanized_name: "Enable discourse connect",
            keywords: [],
            category: "login",
            primary_area: "discourseconnect",
          },
        ],
      })
    );
    const context = buildContext(this.owner);
    await preloadProviders(context);
    const url = async (query, setting) =>
      (await getAsyncItems({ query, scope: "admin", context })).find(
        (item) => item.id === `admin:setting:${setting}`
      )?.url;

    assert.strictEqual(
      await url("google oauth2 logins", "enable_google_oauth2_logins"),
      "/admin/all-settings?filter=enable_google_oauth2_logins"
    );
    assert.strictEqual(
      await url("enable discourse connect", "enable_discourse_connect"),
      "/admin/all-settings?filter=enable_discourse_connect"
    );
  });

  // parity: search.redirect-sections
  test("settings of pages that redirect elsewhere open in All settings", async function (assert) {
    const fixture = adminSearchFixtures["/admin/search/all.json"];
    pretender.get("/admin/search/all.json", () =>
      response({
        ...fixture,
        settings: [
          ...fixture.settings,
          {
            setting: "tag_style",
            humanized_name: "Tag style",
            keywords: [],
            category: "tags",
            primary_area: "content",
          },
        ],
      })
    );
    const context = buildContext(this.owner);
    await preloadProviders(context);

    const tagStyle = (
      await getAsyncItems({ query: "tags tag style", scope: "admin", context })
    ).find((item) => item.id === "admin:setting:tag_style");
    assert.strictEqual(tagStyle?.url, "/admin/all-settings?filter=tag_style");
  });

  // parity: search.no-results
  test("a query nothing matches lists no admin items", async function (assert) {
    const context = buildContext(this.owner);
    await preloadProviders(context);
    const query = "zzznothingmatches";

    const items = [
      ...getSyncItems({ query, scope: "admin", context }),
      ...(await getAsyncItems({ query, scope: "admin", context })),
    ];
    assert.false(items.some((item) => item.id.startsWith("admin:")));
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
    assert.strictEqual(
      report?.url,
      "/admin/features/analytics/reports/reports/admin_logins"
    );

    const theme = (await getAsyncItems({ query: "horizon", context })).find(
      (item) => item.id === "admin:theme:10"
    );
    assert.strictEqual(theme?.icon, "paintbrush");
    assert.strictEqual(
      theme?.url,
      "/admin/features/appearance/themes-and-components/themes/10"
    );
    assert.strictEqual(theme?.subtitle, "Theme · Modern theme.");

    const component = (
      await getAsyncItems({ query: "clickable", context })
    ).find((item) => item.id === "admin:component:59");
    assert.strictEqual(component?.icon, "puzzle-piece");
    assert.strictEqual(
      component?.url,
      "/admin/features/appearance/themes-and-components/themes/59"
    );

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

  test("moderators get only their features, and no admin search", async function (assert) {
    let adminSearchCalled = false;
    pretender.get("/admin/search/all.json", () => {
      adminSearchCalled = true;
      return response(403, {});
    });
    updateCurrentUser({ id: 2, admin: false, moderator: true });
    const context = buildContext(this.owner);
    await preloadProviders(context);

    const ids = (query) =>
      getSyncItems({ query, scope: "admin", context }).map((item) => item.id);
    assert.true(
      ids("watched").includes("admin:feature:moderation/watched-words")
    );
    assert.false(ids("backups").includes("admin:feature:advanced/backups"));

    await getAsyncItems({ query: "logins", context });
    assert.false(adminSearchCalled);
  });

  test("regular users get no admin items", async function (assert) {
    updateCurrentUser({ id: 3, admin: false, moderator: false });
    const context = buildContext(this.owner);
    await preloadProviders(context);

    assert.false(
      (await getAsyncItems({ query: "logins", context })).some((item) =>
        ["reports", "admin", "admin_settings"].includes(item.group)
      )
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
});
