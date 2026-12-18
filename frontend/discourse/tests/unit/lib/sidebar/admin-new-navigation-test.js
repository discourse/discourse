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
      { name: "sentiment", route: "adminReports.show", moderator: true },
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
      tabs: [{ id: "overview", route: "adminReports.index", moderator: true }],
    });
    const [pinned, features] = newNavigationSections({
      router: { currentRoute: null },
      moderator: true,
    });

    assert.deepEqual(
      pinned.links.map((l) => [l.name, l.route]),
      [
        ["admin_ia_dashboard", "admin.dashboard"],
        ["admin_ia_history", "adminHistory"],
        ["admin_review", "adminFeatures.item"],
        ["admin_ia_users", "adminFeatures.item"],
        ["admin_ia_whats_new", "admin.whatsNew"],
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
      ],
      "shortcuts open the feature's home; pinned ones aren't repeated"
    );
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

  test("admins get Home and Dashboard pinned, then the groups", function (assert) {
    const sections = newNavigationSections({ router: {} });

    assert.deepEqual(
      sections[0].links.map((l) => l.name),
      ["admin_ia_home", "admin_ia_dashboard"]
    );
    assert.deepEqual(
      sections.slice(1).map((s) => s.name),
      [
        "ia_group_appearance",
        "ia_group_community",
        "ia_group_members",
        "ia_group_site",
        "ia_group_analytics",
        "ia_group_developer",
        "ia_group_advanced",
      ],
      "AI and Integrations have no core features"
    );
  });

  test("a group links card pages and features straight", function (assert) {
    const links = (id) =>
      newNavigationSections({ router: {} })
        .find((s) => s.name === `ia_group_${id}`)
        .links.map((l) => [l.name, l.routeModels]);

    assert.deepEqual(links("community"), [
      ["admin_ia_section_moderation", ["moderation"]],
      [
        "admin_ia_section_login-and-authentication",
        ["login-and-authentication"],
      ],
      ["admin_ia_section_spaces", ["spaces", "discussion"]],
      ["admin_ia_feature_composer", ["community", "composer"]],
      [
        "admin_ia_feature_emoji-and-reactions",
        ["community", "emoji-and-reactions"],
      ],
      [
        "admin_ia_feature_uploads-and-previews",
        ["community", "uploads-and-previews"],
      ],
    ]);
    assert.false(
      links("site").some(([name]) => name.endsWith("updates")),
      "Updates is on Home"
    );

    addAdminFeature(chatFeature());
    addAdminFeature({
      section: "monetization",
      item: { id: "ads", icon: "rectangle-ad" },
      tabs: [{ id: "settings", settings: ["ads_enabled"] }],
    });
    assert.deepEqual(links("community")[2][1], ["spaces"], "a page of cards");
    const site = links("site").map(([name]) => name);
    assert.strictEqual(
      site[site.indexOf("admin_ia_feature_security") + 1],
      "admin_ia_section_monetization",
      "Monetization's cards follow Security"
    );
  });

  test("a feature linked straight highlights on its pages", function (assert) {
    const router = { currentRoute: route("adminEmojis.settings") };
    const link = newNavigationSections({ router })
      .find((s) => s.name === "ia_group_community")
      .links.find((l) => l.name === "admin_ia_feature_emoji-and-reactions");

    assert.true(link.currentWhen());
    router.currentRoute = route("adminFeatures.item", {
      section_id: "community",
      item_id: "composer",
    });
    assert.false(link.currentWhen());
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
