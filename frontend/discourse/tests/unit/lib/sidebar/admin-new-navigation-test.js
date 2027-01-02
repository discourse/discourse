import { module, test } from "qunit";
import { findAdminIaPage } from "discourse/admin/lib/admin-ia-registry";
import { setAdminIaRouter } from "discourse/lib/admin-ia-routes";
import { resetAdminIaCore } from "discourse/lib/admin-ia-sections";
import { getOwnerWithFallback } from "discourse/lib/get-owner";
import {
  activeItemId,
  activeSectionId,
} from "discourse/lib/sidebar/admin-active-page";
import {
  movedUrls,
  newNavigationSections,
} from "discourse/lib/sidebar/admin-new-navigation";
import { addAdminSidebarSectionLink } from "discourse/lib/sidebar/admin-sidebar";
import {
  addAdminFeature,
  addAdminFeatureTab,
  chatFeature,
} from "discourse/tests/helpers/admin-ia-helpers";

const route = (name, params = {}, parent = null) => ({ name, params, parent });

module("Unit | Lib | Sidebar | admin new navigation", function () {
  test("activeSectionId", function (assert) {
    const item = route("adminFeatures.item", { item_id: "logo" });

    assert.strictEqual(
      activeSectionId(
        route("adminFeatures.item.tab", { tab_id: "logo" }, item)
      ),
      "branding",
      "a feature page"
    );
    assert.strictEqual(
      activeSectionId({
        ...route("adminAllSettings"),
        queryParams: { tab: "logo/logo" },
      }),
      "branding",
      "All settings filtered to a feature's tab"
    );
    assert.strictEqual(
      activeSectionId(route("adminEmojis.settings")),
      "writing",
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
      "advanced",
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
    addAdminFeatureTab({
      item: "composer",
      tab: { id: "polls", plugin: "poll" },
    });
    assert.strictEqual(
      activeSectionId(
        route(
          "adminPlugins.show.settings",
          {},
          route("adminPlugins.show", { plugin_id: "poll" })
        )
      ),
      "writing",
      "a plugin's page, in the section that places the plugin"
    );
    addAdminFeature({
      section: "spaces",
      item: { id: "poll-results", icon: "chart-bar", plugin: "poll" },
      tabs: [{ id: "settings" }],
    });
    assert.strictEqual(
      activeSectionId(route("adminPlugins.show", { plugin_id: "poll" })),
      "spaces",
      "or in its own feature's, when another has a tab of it too"
    );
    assert.strictEqual(
      activeSectionId(route("adminPlugins.show", { plugin_id: "unplaced" })),
      "advanced",
      "or with the list of plugins, when no section places it"
    );
    const schema = {
      ...route("admin.schema"),
      attributes: { featureId: "updates" },
    };
    assert.strictEqual(
      activeSectionId(schema),
      activeSectionId(route("adminFeatures.item", { item_id: "updates" })),
      "the page that edits a feature's setting"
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

  test("activeSectionId and activeItemId tell apart tabs that open a route for other models", function (assert) {
    const edit = "adminPlugins.show.discourse-ai-features.edit";
    addAdminFeatureTab({
      section: "engagement",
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
    assert.strictEqual(activeSectionId(editor("search")), "engagement");
    assert.strictEqual(activeItemId(editor("summarization")), "summaries");
    assert.strictEqual(
      activeItemId(editor("search")),
      "search",
      "a plugin's tab on a core feature"
    );
  });

  test("has no section for plugin pages no feature places", function (assert) {
    addAdminFeature({ ...chatFeature(), section: "nowhere" });
    addAdminSidebarSectionLink("root", {
      name: "custom",
      text: "Custom",
      href: "/admin/custom",
    });

    for (const moderator of [false, true]) {
      const sections = newNavigationSections({ router: {}, moderator });
      assert.deepEqual(
        sections.map((s) => s.name),
        moderator ? ["root", "features"] : ["root", "customize", "manage"],
        moderator ? "for moderators" : "for admins"
      );
      assert.false(
        sections
          .flatMap((s) => s.links)
          .some((l) =>
            ["admin_ia_feature_chat", "admin_additional_root_custom"].includes(
              l.name
            )
          ),
        "no links to them"
      );
    }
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
      pinned.links.map((l) => [l.name, l.href ?? l.route]),
      [
        ["admin_ia_home", "admin.dashboard"],
        ["admin_ia_dashboard", "/admin/features/dashboard/highlights"],
        ["admin_review", "/admin/features/review/queue"],
        ["admin_ia_users", "/admin/features/users/all-users"],
      ]
    );
    assert.deepEqual(
      features.links.map((l) => l.href),
      [
        "/admin/features/logs-and-screening/staff-actions",
        "/admin/features/watched-words/block",
        "/admin/features/groups/all-groups",
        "/admin/features/reports/reports",
        "/admin/features/insights/overview",
        "/admin/features/problem-checks/problems",
      ],
      "shortcuts open the feature's first tab; pinned ones aren't repeated"
    );
  });

  test("moderators get no link to a feature whose tabs are all switched off", function (assert) {
    addAdminFeature({
      section: "analytics",
      item: { id: "sentiment", name: "Sentiment", icon: "face-smile" },
      tabs: [
        { id: "report", moderator: true, requiresSetting: "sentiment_on" },
      ],
    });
    const siteSettings = getOwnerWithFallback().lookup("service:site-settings");
    const linked = () =>
      newNavigationSections({ router: {}, moderator: true })[1].links.some(
        (link) => link.name === "admin_ia_feature_sentiment"
      );

    siteSettings.sentiment_on = true;
    assert.true(linked());

    siteSettings.sentiment_on = false;
    assert.false(linked());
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
        (l) => l.name === `admin_ia_feature_${item}`
      );

    assert.true(link("sentiment").currentWhen(), "its tab's report");
    assert.false(link("reports").currentWhen(), "not every report's feature");
    router.currentRoute = route("adminReport", { type: "signups" });
    assert.true(link("reports").currentWhen(), "any other report");
  });

  test("Account sits under Home once a plugin gives Manage account tabs", function (assert) {
    const rootNames = () =>
      newNavigationSections({ router: {} })[0].links.map((l) => l.name);
    assert.deepEqual(rootNames(), ["admin_ia_home"], "not without tabs");

    addAdminFeatureTab({
      section: "site",
      item: "manage-account",
      tab: { id: "billing", href: "/admin/billing" },
    });

    assert.deepEqual(rootNames(), ["admin_ia_home", "admin_ia_account"]);
    const account = newNavigationSections({ router: {} })[0].links[1];
    assert.strictEqual(account.text, "Account");
    assert.strictEqual(account.href, "/admin/features/manage-account/billing");
  });

  test("a sandbox acting as hosted gets Account and its placeholder pages", function (assert) {
    const siteSettings = getOwnerWithFallback().lookup("service:site-settings");
    siteSettings.admin_spike_hosted = true;
    resetAdminIaCore();
    try {
      assert.deepEqual(
        newNavigationSections({ router: {} })[0].links.map((l) => l.name),
        ["admin_ia_home", "admin_ia_account"]
      );
    } finally {
      siteSettings.admin_spike_hosted = false;
      resetAdminIaCore();
    }
  });

  test("admins get Home pinned, then the headings", function (assert) {
    const sections = newNavigationSections({ router: {} });

    assert.deepEqual(
      sections[0].links.map((l) => l.name),
      ["admin_ia_home"],
      "Dashboard is a Favorite (seeded)"
    );
    assert.deepEqual(
      sections.slice(1).map((s) => [s.name, s.text]),
      [
        ["customize", "Customize"],
        ["manage", "Manage"],
      ]
    );
    assert.deepEqual(
      sections
        .slice(1)
        .map((s) =>
          s.links.map((l) => l.name.replace("admin_ia_section_", ""))
        ),
      [
        [
          "site",
          "appearance",
          "community",
          "login-and-authentication",
          "members",
        ],
        ["analytics", "moderation", "developers", "advanced"],
      ],
      "pages of cards; without plugins: no AI, Monetization or Integrations"
    );
    assert.false(
      sections.flatMap((s) => s.links).some((l) => l.icon),
      "links are text only; icons stay on the pages"
    );
  });

  test("a section links to its page, by the page's name", function (assert) {
    const links = newNavigationSections({ router: {} })
      .slice(1)
      .flatMap((s) => s.links);

    assert.deepEqual(
      links.map((l) => [l.text, l.href]),
      links.map((l) => {
        const page = findAdminIaPage(l.name.replace("admin_ia_section_", ""));
        return [page.name, `/admin/features/${page.id}`];
      })
    );
  });

  test("a section without a feature of its own has no link", function (assert) {
    addAdminFeature({
      section: "ai",
      item: { id: "bot", name: "Bot", icon: "robot", plugin: "discourse-ai" },
      tabs: [{ id: "agents", route: "aiAgents", plugin: "discourse-ai" }],
    });
    const linked = () =>
      newNavigationSections({ router: {} })
        .flatMap((s) => s.links)
        .some((l) => l.name === "admin_ia_section_ai");
    assert.true(linked());

    setAdminIaRouter({
      urlFor() {
        throw new Error("no such route");
      },
    });
    assert.false(linked(), "its plugin is off");
  });

  test("a section's link is highlighted on all of its pages", function (assert) {
    const router = {};
    const feature = (item_id) => route("adminFeatures.item", { item_id });
    const highlighted = (currentRoute) => {
      router.currentRoute = currentRoute;
      return newNavigationSections({ router })
        .slice(1)
        .flatMap((s) => s.links)
        .filter((l) => l.currentWhen())
        .map((l) => l.text);
    };

    for (const [currentRoute, expected] of [
      [feature("site"), ["Site details"]],
      [feature("branding"), ["Appearance"]],
      [route("adminEmojis.settings"), ["Member experience"]],
      [feature("review"), ["Moderation"]],
      [feature("dashboard"), ["Analytics"]],
      [feature("user-defaults"), ["Member experience"]],
      [feature("security"), ["Advanced"]],
      [
        route(
          "adminFeatures.item.tab",
          { tab_id: "what-s-new" },
          feature("updates")
        ),
        ["Site details"],
      ],
      [feature("support"), []],
      [route("admin.dashboard"), []],
    ]) {
      assert.deepEqual(highlighted(currentRoute), expected);
    }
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
