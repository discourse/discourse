import { module, test } from "qunit";
import {
  addAdminFeature,
  addAdminFeatureTab,
} from "discourse/lib/admin-ia-plugin-features";
import {
  activeSectionId,
  movedUrls,
  newNavigationSections,
  unplacedExtraLinks,
  unplacedPluginLinks,
} from "discourse/lib/sidebar/admin-new-navigation";
import { chatFeature } from "discourse/tests/helpers/admin-ia-helpers";

const route = (name, params = {}, parent = null) => ({ name, params, parent });

module("Unit | Lib | Sidebar | admin new navigation", function () {
  test("activeSectionId", function (assert) {
    const item = route("adminFeatures.item", {
      section_id: "appearance",
      item_id: "branding",
    });

    assert.strictEqual(
      activeSectionId(
        route("adminFeatures.item.tab", { tab_id: "logo" }, item)
      ),
      "appearance",
      "a feature page"
    );
    assert.strictEqual(
      activeSectionId({
        ...route("adminAllSettings"),
        queryParams: { tab: "branding/logo" },
      }),
      "appearance",
      "All settings filtered to a feature's tab"
    );
    assert.strictEqual(
      activeSectionId(route("adminEmojis.settings")),
      "community",
      "a page the section covers"
    );
    assert.strictEqual(
      activeSectionId(
        route(
          "adminEmail.serverSettings.index",
          {},
          route("adminEmail.serverSettings")
        )
      ),
      "site",
      "a child of a covered page"
    );
    assert.strictEqual(
      activeSectionId(
        route(
          "adminCustomizeThemes.show.index",
          {},
          route("adminCustomizeThemes.show", {}, route("adminCustomizeThemes"))
        )
      ),
      "appearance",
      "a detail page reached from an embedded tab"
    );
    assert.strictEqual(
      activeSectionId(
        route(
          "adminPlugins.show.settings",
          {},
          route("adminPlugins.show", { plugin_id: "poll" })
        )
      ),
      "community",
      "a plugin's page, in the section that places the plugin"
    );
    assert.strictEqual(
      activeSectionId(route("admin.dashboard")),
      undefined,
      "Home"
    );
    assert.strictEqual(
      activeSectionId(route("discovery.latest")),
      undefined,
      "anything else"
    );
  });

  test("activeSectionId tells apart tabs that open a route for other models", function (assert) {
    const edit = "adminPlugins.show.discourse-ai-features.edit";
    addAdminFeatureTab({
      section: "site",
      item: "search",
      tab: {
        id: "ai-search",
        route: edit,
        routeModels: ["discourse-ai", "search"],
      },
    });
    addAdminFeature({
      section: "ai",
      item: { id: "summaries", icon: "list-ul", plugin: "discourse-ai" },
      tabs: [
        {
          id: "settings",
          route: edit,
          routeModels: ["discourse-ai", "summarization"],
        },
      ],
    });
    const editor = (moduleName) =>
      route(
        edit,
        { id: moduleName },
        route("adminPlugins.show", { plugin_id: "discourse-ai" })
      );

    assert.strictEqual(activeSectionId(editor("summarization")), "ai");
    assert.strictEqual(activeSectionId(editor("search")), "site");
  });

  test("unplacedPluginLinks keeps plugin pages the IA doesn't place", function (assert) {
    addAdminFeature(chatFeature());
    addAdminFeatureTab({
      section: "site",
      item: "security",
      tab: { id: "captcha-test", plugin: "discourse-captcha" },
    });
    const links = [
      { name: "chat", routeModels: ["chat"] },
      { name: "captcha", routeModels: ["discourse-captcha"] },
      { name: "poll", routeModels: ["poll"] },
      { name: "custom", routeModels: ["my-custom-plugin"] },
    ];

    assert.deepEqual(
      unplacedPluginLinks(links).map((l) => l.name),
      ["custom"]
    );
  });

  test("links plugins add to today's sections leave Other once a feature covers them", function (assert) {
    addAdminFeature(chatFeature());
    const links = [
      { name: "sentiment", route: "adminReport", moderator: true },
      { name: "chat", route: "adminPlugins.show.x", routeModels: ["chat"] },
      { name: "custom", route: "adminPlugins.show.y", routeModels: ["mine"] },
    ];

    assert.deepEqual(
      unplacedExtraLinks(links).map((l) => l.name),
      ["custom"]
    );
    assert.false(
      newNavigationSections({
        router: {},
        moderator: true,
        extraLinks: links,
      }).some((s) => s.name === "other"),
      "no empty Other for moderators"
    );
  });

  test("moderators get pinned links and Moderation's features directly", function (assert) {
    addAdminFeature({
      section: "analytics",
      item: { id: "insights", name: "Insights", icon: "eye" },
      tabs: [{ id: "overview", route: "adminReports", moderator: true }],
    });
    const [pinned, features] = newNavigationSections({
      router: { currentRoute: null },
      moderator: true,
    });

    assert.deepEqual(
      pinned.links.map((l) => [l.name, l.route]),
      [
        ["admin_ia_home", "admin.dashboard"],
        ["admin_ia_dashboard", "adminFeatures.item"],
        ["admin_review", "adminFeatures.item"],
        ["admin_ia_users", "adminFeatures.item"],
      ]
    );
    assert.deepEqual(
      features.links.map((l) => l.routeModels),
      [
        ["moderation", "logs-and-screening"],
        ["moderation", "watched-words"],
        ["members", "groups"],
        ["analytics", "reports"],
        ["analytics", "insights"],
        ["advanced", "problem-checks"],
      ],
      "shortcuts open the feature's home; pinned ones aren't repeated"
    );
  });

  test("a moderator's feature link highlights on its feature's pages", function (assert) {
    addAdminFeature({
      section: "analytics",
      item: { id: "sentiment", name: "Sentiment", icon: "face-smile" },
      tabs: [
        {
          id: "report",
          route: "adminReport",
          routeModels: ["sentiment_analysis"],
          moderator: true,
        },
      ],
    });
    const router = {
      currentRoute: route("adminReport", { type: "sentiment_analysis" }),
    };
    const link = (item) =>
      newNavigationSections({ router, moderator: true })[1].links.find(
        (l) => l.routeModels[1] === item
      );

    assert.true(link("sentiment").currentWhen(), "its tab's report");
    assert.false(link("reports").currentWhen(), "not every report's feature");
    router.currentRoute = route("adminReport", { type: "signups" });
    assert.true(link("reports").currentWhen(), "any other report");
  });

  test("Manage account is pinned once a plugin gives it tabs", function (assert) {
    const account = () =>
      newNavigationSections({ router: {} })[0].links.find(
        (l) => l.name === "admin_ia_account"
      );

    assert.strictEqual(account(), undefined);

    addAdminFeatureTab({
      section: "site",
      item: "manage-account",
      tab: { id: "billing", href: "/admin/billing" },
    });
    assert.deepEqual(account().routeModels, ["site", "manage-account"]);
  });

  test("admins get Home and Dashboard pinned, then Features", function (assert) {
    const sections = newNavigationSections({ router: {} });

    assert.deepEqual(
      sections[0].links.map((l) => l.name),
      ["admin_ia_home", "admin_ia_dashboard"]
    );
    assert.deepEqual(
      sections.slice(1).map((s) => s.name),
      ["features"]
    );
    assert.deepEqual(
      sections[1].links.map((l) => [l.text, l.routeModels]),
      [
        ["Appearance", ["appearance"]],
        ["Community", ["community"]],
        ["Members", ["members"]],
        ["Site", ["site"]],
        ["Analytics", ["analytics"]],
        ["Developer", ["developers"]],
        ["Advanced", ["advanced"]],
      ],
      "AI and Integrations have no core features"
    );
  });

  test("a group's link highlights on its sections' pages", function (assert) {
    const router = { currentRoute: route("adminEmojis.settings") };
    const link = (id) =>
      newNavigationSections({ router })[1].links.find(
        (l) => l.name === `admin_ia_section_${id}`
      );
    const feature = (section_id, item_id) =>
      route("adminFeatures.item", { section_id, item_id });

    assert.true(link("community").currentWhen(), "a page a feature covers");
    router.currentRoute = feature("moderation", "review");
    assert.true(link("community").currentWhen(), "a card's feature");
    assert.false(link("members").currentWhen());
    router.currentRoute = feature("analytics", "dashboard");
    assert.false(link("analytics").currentWhen(), "Dashboard is pinned");
  });

  test("movedUrls", function (assert) {
    const urls = ["/admin/a", "/admin/b", "/admin/c"];

    assert.deepEqual(movedUrls(urls, "/admin/c", 0), [
      "/admin/c",
      "/admin/a",
      "/admin/b",
    ]);
    assert.deepEqual(movedUrls(urls, "/admin/a", undefined), [
      "/admin/b",
      "/admin/c",
      "/admin/a",
    ]);
    assert.strictEqual(movedUrls(urls, "/admin/b", 2), undefined, "no-op");
    assert.strictEqual(movedUrls(urls, "/latest", 0), undefined, "not ours");
  });

  test("Favorites reorder by drag and take admin links dropped in", function (assert) {
    const calls = [];
    const favorites = {
      pages: [
        { url: "/admin/users", title: "Users", icon: "users" },
        { url: "/admin/badges", title: "Badges", icon: "certificate" },
      ],
      reorder: (urls) => calls.push(["reorder", urls]),
      add: (page) => calls.push(["add", page.url]),
    };
    const section = newNavigationSections({ router: {}, favorites }).find(
      (s) => s.name === "favorites"
    );
    const dropped = (url) => ({
      getURLs: () => [url],
      getHTML: () => null,
      getText: () => null,
      getStringData: () => null,
    });

    section.onLinkMove({ value: "/admin/badges" }, 0);
    section.onLinkDrop(dropped(`${window.location.origin}/admin/backups`));
    section.onLinkDrop(dropped("https://example.com/admin/backups"));

    assert.deepEqual(calls, [
      ["reorder", ["/admin/badges", "/admin/users"]],
      ["add", "/admin/backups"],
    ]);
    assert.true(
      newNavigationSections({ router: {}, favorites, moderator: true }).some(
        (s) => s.name === "favorites"
      ),
      "moderators too"
    );
  });
});
