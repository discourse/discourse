import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import { resetAdminFeatures } from "discourse/admin/lib/admin-ia-plugin-features";
import { adminPageRedirectTarget } from "discourse/admin/lib/admin-page-redirects";
import { withoutPrefix } from "discourse/lib/get-url";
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
import {
  adminNavProvider,
  resetAdminProviderCache,
} from "discourse/static/command-center/providers/admin-provider";
import adminSearchFixtures from "discourse/tests/fixtures/admin-search-fixtures";
import {
  addAdminFeature,
  tabSettings,
} from "discourse/tests/helpers/admin-ia-helpers";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import {
  logIn,
  updateCurrentUser,
} from "discourse/tests/helpers/qunit-helpers";
import { i18n } from "discourse-i18n";

module(
  "Unit | Lib | command-center-admin-provider | new navigation",
  function (hooks) {
    setupTest(hooks);

    let registryRequests;

    hooks.beforeEach(function () {
      registryRequests = 0;
      pretender.get("/admin/features/registry.json", () => {
        registryRequests++;
        return response({
          adminFeatures: { redirects: [] },
          adminTabSettings: tabSettings(),
        });
      });
      pretender.get("/admin/search/all.json", () =>
        response({
          ...adminSearchFixtures["/admin/search/all.json"],
          settings: [
            ...adminSearchFixtures["/admin/search/all.json"].settings,
            { setting: "logo", humanized_name: "Logo", category: "branding" },
          ],
        })
      );
      pretender.get("/admin/config/site_settings.json", () =>
        response({
          site_settings: [{ setting: "enable_gifs", type: "bool", value: "f" }],
        })
      );
      pretender.get("/u/search/users", () =>
        response({ users: [], groups: [] })
      );
      PreloadStore.remove("adminFeatures");
      PreloadStore.remove("adminTabSettings");
      resetAdminProviderCache();
      logIn(this.owner);
      updateCurrentUser({ id: 1, admin: true, moderator: false });
      this.siteSettings = this.owner.lookup("service:site-settings");
    });

    hooks.afterEach(function () {
      PreloadStore.remove("adminFeatures");
      PreloadStore.remove("adminTabSettings");
      resetAdminFeatures();
      resetAdminProviderCache();
      clearAdditionalAdminSidebarSectionLinks();
    });

    async function search(owner, query) {
      const context = buildContext(owner);
      await preloadProviders(context);
      return [
        ...getSyncItems({ query, scope: "admin", context }),
        ...(await getAsyncItems({ query, scope: "admin", context })),
      ];
    }

    const find = (items, id) => items.find((item) => item.id === id);

    test("off: no registry, today's pages and setting pages", async function (assert) {
      this.siteSettings.admin_new_navigation = false;

      const backups = await search(this.owner, "backups");
      const title = find(
        await search(this.owner, "title"),
        "admin:setting:title"
      );

      assert.strictEqual(registryRequests, 0, "doesn't load the registry");
      assert.true(
        backups.some((item) => item.id === "admin:page:admin_backups")
      );
      assert.false(
        backups.some((item) => item.id.startsWith("admin:feature:"))
      );
      assert.strictEqual(title.url, "/admin/config/about?filter=title");
      assert.false(
        (await search(this.owner, "gifs")).some((item) =>
          /^admin-(feature-toggle|all-settings):/.test(item.id)
        ),
        "no feature actions"
      );
    });

    test("on: lists features and tabs next to today's other pages", async function (assert) {
      this.siteSettings.admin_new_navigation = true;
      addAdminSidebarSectionLink("plugins", {
        name: "custom",
        href: "/admin/custom",
        text: "Custom page",
      });

      const backups = await search(this.owner, "backups");

      assert.strictEqual(registryRequests, 1, "loads the registry once");
      assert.strictEqual(
        find(backups, "admin:feature:advanced/backups")?.url,
        "/admin/features/advanced/backups/overview"
      );
      const debug = await search(this.owner, "debug");
      assert.strictEqual(
        find(debug, "admin:feature:developers/debug")?.url,
        "/admin/features/developers/debug/debug"
      );
      assert.notStrictEqual(
        find(
          await search(this.owner, "error logs"),
          "admin:page:admin_logs_error_logs"
        ),
        undefined,
        "keeps today's page no feature tab opens (Debug links it from a card)"
      );
      assert.true(
        (await search(this.owner, "custom page")).some(
          (item) => item.url === "/admin/custom"
        ),
        "keeps today's pages no feature opens"
      );
      assert.strictEqual(
        find(await search(this.owner, "history"), "admin:feature:history")?.url,
        "/admin/history"
      );
      assert.strictEqual(
        find(
          await search(this.owner, "all settings"),
          "admin:feature:all_settings"
        )?.url,
        "/admin/all-settings"
      );
      assert.strictEqual(
        find(
          await search(this.owner, "recent changes"),
          "admin:feature:recent_changes"
        )?.url,
        "/admin/recent-changes"
      );
    });

    test("on: a feature's own name finds it first", async function (assert) {
      this.siteSettings.admin_new_navigation = true;

      for (const [name, id] of [
        ["Search", "admin:feature:site/search"],
        ["Backups", "admin:feature:advanced/backups"],
      ]) {
        assert.strictEqual((await search(this.owner, name))[0].id, id);
      }
    });

    test("on: a feature opens its first tab, so they're listed once", async function (assert) {
      this.siteSettings.admin_new_navigation = true;
      addAdminFeature({
        section: "community",
        item: { id: "boards", name: "Boards" },
        tabs: [
          { id: "list", name: "List", route: "adminUsersList" },
          { id: "more", name: "More", stub: true },
        ],
      });

      const boards = await search(this.owner, "boards");
      const urlOf = (id) =>
        find(boards, `admin:feature:community/boards${id}`)?.url;
      assert.strictEqual(urlOf(""), "/admin/users/list");
      assert.strictEqual(urlOf("/list"), urlOf(""));
    });

    async function todaysPages(owner) {
      const context = buildContext(owner);
      await preloadProviders(context);
      return adminNavProvider
        .getItems("", context)
        .filter((item) => item.id.startsWith("admin:page:"));
    }

    test("on: drops today's pages a feature tab shows in place", async function (assert) {
      this.siteSettings.admin_new_navigation = true;

      const backups = await search(this.owner, "backups");

      assert.strictEqual(
        find(backups, "admin:feature:advanced/backups/backups")?.url,
        "/admin/features/advanced/backups/backups"
      );
      assert.strictEqual(
        find(backups, "admin:page:admin_backups"),
        undefined,
        "not today's page, which opens the tab"
      );
    });

    test("on: lists no today's page that opens a feature tab", async function (assert) {
      this.siteSettings.admin_new_navigation = true;
      const currentUser = this.owner.lookup("service:current-user");
      const router = this.owner.lookup("service:router");

      const opensTab = (await todaysPages(this.owner))
        .filter((page) =>
          adminPageRedirectTarget(withoutPrefix(page.url), currentUser, router)
        )
        .map((page) => page.url);

      assert.deepEqual(opensTab, []);
    });

    test("on: moderators don't get today's pages their tabs show either", async function (assert) {
      this.siteSettings.admin_new_navigation = true;
      updateCurrentUser({ id: 2, admin: false, moderator: true });

      const urls = (await todaysPages(this.owner)).map((page) => page.url);

      assert.false(urls.includes("/admin/customize/watched_words"));
      assert.false(urls.includes("/admin/logs/screened_urls"));
    });

    for (const [who, user] of [
      ["admins", { id: 1, admin: true, moderator: false }],
      ["moderators", { id: 2, admin: false, moderator: true }],
    ]) {
      test(`on: ${who} find Review once`, async function (assert) {
        this.siteSettings.admin_new_navigation = true;
        updateCurrentUser(user);

        const review = await search(this.owner, "review");

        assert.notStrictEqual(
          find(review, "admin:feature:moderation/review"),
          undefined
        );
        assert.strictEqual(find(review, "admin:page:admin_review"), undefined);
      });
    }

    function addOtherPages() {
      addAdminFeature({
        section: "nowhere",
        item: { id: "mine", name: "Unplaced thing", icon: "plug" },
        tabs: [{ id: "page", href: "/admin/plugins/mine" }],
      });
      addAdminSidebarSectionLink("root", {
        name: "rooted",
        href: "/admin/rooted",
        text: "Rooted thing",
        moderator: true,
      });
    }

    const urls = (items, url) => items.filter((item) => item.url === url);

    test("on: lists the sidebar's Other pages once", async function (assert) {
      this.siteSettings.admin_new_navigation = true;
      addOtherPages();

      const unplaced = await search(this.owner, "unplaced thing");
      const rooted = await search(this.owner, "rooted thing");

      assert.strictEqual(
        find(unplaced, "admin:page:admin_ia_feature_mine")?.url,
        "/admin/plugins/mine",
        "a plugin feature whose section doesn't exist"
      );
      assert.strictEqual(
        urls(rooted, "/admin/rooted").length,
        1,
        "a link a plugin adds to the root, once"
      );
    });

    test("on: moderators' Other pages are the plugin links only", async function (assert) {
      this.siteSettings.admin_new_navigation = true;
      updateCurrentUser({ id: 2, admin: false, moderator: true });
      addOtherPages();

      assert.deepEqual(
        urls(await search(this.owner, "unplaced thing"), "/admin/plugins/mine"),
        []
      );
      assert.strictEqual(
        urls(await search(this.owner, "rooted thing"), "/admin/rooted").length,
        1
      );
    });

    test("off: no Other pages", async function (assert) {
      this.siteSettings.admin_new_navigation = false;
      addOtherPages();

      assert.deepEqual(
        urls(await search(this.owner, "unplaced thing"), "/admin/plugins/mine"),
        []
      );
      assert.strictEqual(
        urls(await search(this.owner, "rooted thing"), "/admin/rooted").length,
        1,
        "today's page"
      );
    });

    test("on: /admin is Home, and the dashboard is its feature", async function (assert) {
      this.siteSettings.admin_new_navigation = true;

      const home = find(
        await search(this.owner, "home"),
        "admin:page:admin_home"
      );
      const dashboard = find(
        await search(this.owner, "dashboard"),
        "admin:feature:analytics/dashboard"
      );

      assert.strictEqual(home?.url, "/admin");
      assert.strictEqual(home?.label, i18n("admin.new_navigation.home.title"));
      assert.strictEqual(
        dashboard?.url,
        "/admin/features/analytics/dashboard/highlights"
      );
    });

    test("off: /admin is the dashboard", async function (assert) {
      this.siteSettings.admin_new_navigation = false;

      const dashboard = find(
        await search(this.owner, "dashboard"),
        "admin:page:admin_home"
      );

      assert.strictEqual(dashboard?.url, "/admin");
      assert.strictEqual(
        dashboard?.label,
        i18n("admin.config.dashboard.title")
      );
    });

    test("on: lists today's pages until the features load", function (assert) {
      this.siteSettings.admin_new_navigation = true;
      const context = buildContext(this.owner);

      const ids = getSyncItems({
        query: "backups",
        scope: "admin",
        context,
      }).map((item) => item.id);

      assert.true(ids.includes("admin:page:admin_backups"));
      assert.false(ids.some((id) => id.startsWith("admin:feature:")));
    });

    test("on: settings open in All settings, named by their tab", async function (assert) {
      this.siteSettings.admin_new_navigation = true;

      const logo = find(await search(this.owner, "logo"), "admin:setting:logo");
      const title = find(
        await search(this.owner, "title"),
        "admin:setting:title"
      );

      assert.strictEqual(logo.url, "/admin/all-settings?filter=logo");
      assert.strictEqual(logo.label, "Branding › Logo › Logo");
      assert.strictEqual(title.url, "/admin/all-settings?filter=title");
    });

    test("on: offers to turn features on and to search all settings", async function (assert) {
      this.siteSettings.admin_new_navigation = true;

      const items = await search(this.owner, "gifs");

      assert.strictEqual(
        find(items, "admin-feature-toggle:enable_gifs")?.label,
        "Turn on Emoji & reactions › GIFs"
      );
      assert.strictEqual(
        find(items, "admin-all-settings:gifs")?.url,
        "/admin/all-settings?filter=gifs"
      );
    });

    test("on: enter opens the page a name finds, and only switches it when asked to", async function (assert) {
      this.siteSettings.admin_new_navigation = true;
      const first = async (query) => {
        const items = (await search(this.owner, query)).sort(
          (a, b) => b.score - a.score
        );
        assert.notStrictEqual(
          find(items, "admin-feature-toggle:enable_gifs"),
          undefined
        );
        return items[0].id;
      };

      assert.true((await first("gifs")).startsWith("admin:"));
      assert.strictEqual(
        await first("turn on gifs"),
        "admin-feature-toggle:enable_gifs"
      );
    });

    test("on: moderators get their features and no admin actions", async function (assert) {
      this.siteSettings.admin_new_navigation = true;
      updateCurrentUser({ id: 2, admin: false, moderator: true });

      const watched = await search(this.owner, "watched");

      assert.true(
        watched.some(
          (item) => item.id === "admin:feature:moderation/watched-words"
        )
      );
      assert.false(
        (await search(this.owner, "backups")).some(
          (item) => item.id === "admin:feature:advanced/backups"
        )
      );
      assert.false(
        (await search(this.owner, "gifs")).some((item) =>
          /^admin-(feature-toggle|all-settings):/.test(item.id)
        )
      );
      assert.strictEqual(
        find(
          await search(this.owner, "recent changes"),
          "admin:feature:recent_changes"
        ),
        undefined,
        "no setting changes"
      );
    });
  }
);
