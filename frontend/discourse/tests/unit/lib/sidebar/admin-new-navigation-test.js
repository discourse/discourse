import { getOwner } from "@ember/owner";
import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import {
  activeItemId,
  activeSectionId,
  featuresSection,
  otherSection,
  pinnedRootSection,
  pluginRootLinks,
} from "discourse/admin/lib/sidebar/admin-new-navigation";
import PreloadStore from "discourse/lib/preload-store";
import { ADMIN_NAV_MAP } from "discourse/lib/sidebar/admin-nav-map";
import {
  addAdminFeature,
  addAdminFeatureTab,
} from "discourse/tests/helpers/admin-ia-helpers";

const route = (name, params = {}, parent = null) => ({ name, params, parent });

// Today's root section as the sidebar gets it, with a link a plugin added.
function todaysRoot({ moderator = false } = {}) {
  const root = structuredClone(
    ADMIN_NAV_MAP.find((section) => section.name === "root")
  );
  root.links.push(
    { name: "admin_upcoming_changes", route: "adminConfig.upcomingChanges" },
    { name: "plugin_root_link", href: "/admin/plugins/mine", moderator: true }
  );
  if (moderator) {
    root.links = root.links.filter((link) => link.moderator);
  }
  return root;
}

const linkNames = (section) => section.links.map((link) => link.name);

module("Unit | Lib | Sidebar | admin new navigation", function (hooks) {
  setupTest(hooks);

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

  test("the page that edits a setting is in the setting's feature", function (assert) {
    PreloadStore.store("adminTabSettings", {
      "updates/experimental": { common: ["dsa_community_rules"] },
    });
    const schema = route("admin.schema", {
      setting_name: "dsa_community_rules",
    });

    assert.strictEqual(activeItemId(schema), "updates");
    assert.strictEqual(activeSectionId(schema), "site");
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

  test("activeItemId", function (assert) {
    assert.strictEqual(
      activeItemId(route("adminFeatures.item", { item_id: "branding" })),
      "branding",
      "a feature page"
    );
    assert.strictEqual(
      activeItemId({
        ...route("adminAllSettings"),
        queryParams: { tab: "branding/logo" },
      }),
      "branding",
      "All settings filtered to a feature's tab"
    );
    assert.strictEqual(
      activeItemId(
        route("adminDashboard.general", {}, route("adminDashboard"))
      ),
      "dashboard",
      "today's page a feature covers"
    );
    assert.strictEqual(
      activeItemId(route("admin.dashboard")),
      undefined,
      "Home"
    );
  });

  test("admins get a link per group, lit on today's pages too", function (assert) {
    const router = { currentRoute: route("adminEmojis.settings") };
    const link = (id) =>
      featuresSection({ router }).links.find(
        (l) => l.name === `admin_ia_section_${id}`
      );
    const feature = (section_id, item_id) =>
      route("adminFeatures.item", { section_id, item_id });

    assert.true(link("community").currentWhen(), "a page a feature covers");
    router.currentRoute = feature("moderation", "review");
    assert.true(link("community").currentWhen(), "a card's feature");
    assert.false(link("members").currentWhen());
    router.currentRoute = feature("analytics", "dashboard");
    assert.false(
      link("analytics").currentWhen(),
      "the root section links to Dashboard"
    );
    router.currentRoute = route("adminDashboard");
    assert.false(link("analytics").currentWhen(), "today's dashboard too");
  });

  test("moderators get Moderation's features directly", function (assert) {
    addAdminFeature({
      section: "analytics",
      item: { id: "insights", name: "Insights", icon: "eye" },
      tabs: [{ id: "overview", route: "adminReports", moderator: true }],
    });
    const { links } = featuresSection({
      router: { currentRoute: null },
      moderator: true,
    });

    assert.deepEqual(
      links.map((l) => [l.route, l.routeModels]),
      [
        ["adminFeatures.item", ["moderation", "logs-and-screening"]],
        ["adminFeatures.item", ["moderation", "watched-words"]],
        ["adminFeatures.item", ["members", "groups"]],
        ["adminFeatures.item", ["analytics", "reports"]],
        ["adminFeatures.item", ["analytics", "insights"]],
        ["adminFeatures.item", ["advanced", "problem-checks"]],
      ],
      "shortcuts open the feature's home; the root's Dashboard, Review and Users aren't repeated"
    );
  });

  test("moderators get no link to a feature whose tabs are all switched off", function (assert) {
    addAdminFeature({
      section: "analytics",
      item: { id: "sentiment", name: "Sentiment", icon: "face-smile" },
      tabs: [
        {
          id: "report",
          route: "adminReports.show",
          moderator: true,
          requiresSetting: "enable_form_templates",
        },
      ],
    });
    const siteSettings = getOwner(this).lookup("service:site-settings");
    const names = () =>
      linkNames(featuresSection({ router: {}, moderator: true }));

    siteSettings.enable_form_templates = true;
    assert.true(names().includes("admin_ia_feature_sentiment"));

    siteSettings.enable_form_templates = false;
    assert.false(names().includes("admin_ia_feature_sentiment"));
  });

  test("a moderator's feature link is lit on its feature's pages", function (assert) {
    addAdminFeature({
      section: "analytics",
      item: { id: "sentiment", name: "Sentiment", icon: "face-smile" },
      tabs: [
        {
          id: "report",
          route: "adminReports.show",
          routeModels: ["sentiment_analysis"],
          moderator: true,
        },
      ],
    });
    const report = (type) =>
      route("adminReports.show", { type }, route("adminReports"));
    const router = { currentRoute: report("sentiment_analysis") };
    const link = (item) =>
      featuresSection({ router, moderator: true }).links.find(
        (l) => l.routeModels[1] === item
      );

    assert.true(link("sentiment").currentWhen(), "its tab's report");
    assert.false(link("reports").currentWhen(), "not every report's feature");
    router.currentRoute = report("signups");
    assert.true(link("reports").currentWhen(), "any other report");
    router.currentRoute = route("adminFeatures.item", {
      section_id: "moderation",
      item_id: "groups",
    });
    assert.true(link("groups").currentWhen(), "a shortcut's feature page");
    router.currentRoute = route("adminWatchedWords.action", {
      action_id: "block",
    });
    assert.true(link("watched-words").currentWhen(), "today's page");
  });

  test("Other lists plugin features whose section doesn't exist", function (assert) {
    assert.strictEqual(otherSection(), undefined, "none, no section");

    addAdminFeature({
      section: "nowhere",
      item: { id: "mine", name: "Mine", icon: "plug" },
      tabs: [{ id: "page", href: "/admin/plugins/mine" }],
    });
    addAdminFeature({
      section: "community",
      item: { id: "placed", name: "Placed", icon: "plug" },
      tabs: [{ id: "page", href: "/admin/plugins/placed" }],
    });

    assert.deepEqual(
      otherSection().links.map((l) => [l.name, l.href, l.text]),
      [["admin_ia_feature_mine", "/admin/plugins/mine", "Mine"]]
    );
  });

  test("Other lists the links plugins add to the root section", function (assert) {
    const extraLinks = pluginRootLinks(todaysRoot());
    assert.deepEqual(
      extraLinks.map((l) => l.name),
      ["plugin_root_link"],
      "only the plugin's"
    );

    addAdminFeature({
      section: "nowhere",
      item: { id: "mine", name: "Mine", icon: "plug" },
      tabs: [{ id: "page", href: "/admin/plugins/mine" }],
    });

    assert.deepEqual(linkNames(otherSection({ extraLinks })), [
      "admin_ia_feature_mine",
      "plugin_root_link",
    ]);
    assert.deepEqual(
      linkNames(otherSection({ extraLinks, moderator: true })),
      ["plugin_root_link"],
      "moderators: only plugin links"
    );
    assert.strictEqual(
      otherSection({ moderator: true }),
      undefined,
      "moderators without plugin links: none"
    );
  });

  test("admins' root section pins Home and the dashboard", function (assert) {
    const root = pinnedRootSection(todaysRoot());

    assert.deepEqual(linkNames(root), ["admin_home", "admin_dashboard"]);
    assert.true(root.hideSectionHeader, "still today's root section");
    const [home, dashboard] = root.links;
    assert.strictEqual(home.label, "admin.new_navigation.home.title");
    assert.strictEqual(home.description, undefined);
    assert.true(home.updatesDot, "Home takes the Updates dot");
    assert.strictEqual(dashboard.route, "adminDashboard");
  });

  test("admins' root section pins Account once a plugin gives it tabs", function (assert) {
    addAdminFeatureTab({
      section: "site",
      item: "manage-account",
      tab: { id: "plan", href: "/admin/plugins/hosting" },
    });
    const account = pinnedRootSection(todaysRoot()).links[2];

    assert.strictEqual(account.name, "admin_ia_account");
    assert.strictEqual(account.route, "adminFeatures.item");
    assert.strictEqual(account.routeModels[1], "manage-account");
    assert.strictEqual(account.text, "Manage account");
  });

  test("moderators' root section pins Home, the dashboard, Review and Users", function (assert) {
    const root = pinnedRootSection(todaysRoot({ moderator: true }), {
      moderator: true,
    });

    assert.deepEqual(linkNames(root), [
      "admin_home",
      "admin_dashboard",
      "admin_review",
      "admin_users",
    ]);
    assert.strictEqual(root.links[2].route, "review");
    assert.strictEqual(root.links[3].route, "adminUsers");
  });
});
