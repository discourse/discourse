import { module, test } from "qunit";
import {
  featurePath,
  featureRouteModels,
  featureTabForRoute,
  featureTabUrl,
} from "discourse/admin/lib/admin-ia-feature-route";
import { resetAdminFeatures } from "discourse/admin/lib/admin-ia-plugin-features";
import { adminIaSections } from "discourse/admin/lib/admin-ia-registry";
import PreloadStore from "discourse/lib/preload-store";
import {
  addAdminFeature,
  adminFeatureUrl,
} from "discourse/tests/helpers/admin-ia-helpers";

const route = (name, params = {}, parent = null) => ({
  name,
  params,
  parent,
});

// Leaf first, as Ember's RouteInfo parents.
const DETAIL_PAGES = [
  [["adminUser.index", "adminUser", "adminUsers"], "users/all-users"],
  [["adminBadge"], "badges/badges"],
  [["adminApiKey"], "api-keys/api-keys"],
  [["adminWebHook"], "webhooks/settings"],
  [["adminMcpClient"], "mcp-server/oauth-clients"],
  [["adminMcpAccessEdit"], "mcp-server/access"],
];

const chain = (names) =>
  names.reduceRight((parent, name) => route(name, {}, parent), null);

module("Unit | Lib | admin IA feature route", function () {
  test("a tab's URL names its section, feature and tab", function (assert) {
    assert.strictEqual(
      featureTabUrl({
        section: { id: "appearance" },
        item: { id: "branding" },
        tab: { id: "fonts" },
      }),
      "/admin/features/appearance/branding/fonts"
    );
  });

  test("a feature's URL finds its section from the feature", function (assert) {
    assert.strictEqual(
      featurePath("branding"),
      "/admin/features/appearance/branding"
    );
    assert.strictEqual(
      featurePath("branding", "fonts"),
      "/admin/features/appearance/branding/fonts"
    );
    assert.strictEqual(
      featurePath("moderation", "flags"),
      "/admin/features/moderation/moderation/flags",
      "the feature that shares its section's id"
    );
    assert.deepEqual(featureRouteModels("users"), ["members", "users"]);
    assert.strictEqual(
      featureTabUrl({
        section: { id: "community" },
        item: { id: "branding" },
        tab: { id: "fonts" },
      }),
      "/admin/features/appearance/branding/fonts",
      "the feature's own section wins over the one it's listed in"
    );
  });

  test("every feature's URL names the section it's in", function (assert) {
    for (const section of adminIaSections()) {
      for (const item of section.items.filter((i) => !i.shortcut)) {
        for (const tab of item.tabs) {
          assert.strictEqual(
            featurePath(item.id, tab.id),
            `/admin/features/${section.id}/${item.id}/${tab.id}`,
            `${item.id}/${tab.id}`
          );
        }
      }
    }
  });

  test("a plugin's feature has a URL in the section it's placed in", function (assert) {
    addAdminFeature({
      section: "spaces",
      item: { id: "mine", name: "Mine", icon: "plug" },
      tabs: [{ id: "settings", name: "Settings", settings: ["title"] }],
    });
    try {
      assert.strictEqual(
        featurePath("mine", "settings"),
        "/admin/features/spaces/mine/settings"
      );
      assert.strictEqual(
        adminFeatureUrl("mine", "settings"),
        featurePath("mine", "settings")
      );
    } finally {
      resetAdminFeatures();
    }
  });

  test("a feature no section has", function (assert) {
    assert.strictEqual(featurePath("nowhere"), null, "has no URL");
    assert.strictEqual(
      featureTabUrl({
        section: { id: "somewhere" },
        item: { id: "nowhere" },
        tab: { id: "page" },
      }),
      "/admin/features/somewhere/nowhere/page",
      "is found in the section it's listed in"
    );
    assert.deepEqual(featureRouteModels("nowhere", "somewhere"), [
      "somewhere",
      "nowhere",
    ]);
  });

  test("adminFeatureUrl", function (assert) {
    assert.strictEqual(
      adminFeatureUrl("branding"),
      "/admin/features/appearance/branding"
    );
    assert.strictEqual(
      adminFeatureUrl("branding", "fonts"),
      "/admin/features/appearance/branding/fonts"
    );
  });

  test("detail pages belong to the tab they're reached from", function (assert) {
    for (const [names, expected] of DETAIL_PAGES) {
      const { item, tab } = featureTabForRoute(chain(names)) ?? {};
      assert.strictEqual(`${item?.id}/${tab?.id}`, expected, names[0]);
    }
  });

  test("a theme's pages are details of the Themes tab", function (assert) {
    for (const leaf of [
      "adminCustomizeThemes.show.index",
      "adminCustomizeThemes.edit",
    ]) {
      const names = leaf.endsWith(".index")
        ? [leaf, "adminCustomizeThemes.show", "adminCustomizeThemes"]
        : [leaf, "adminCustomizeThemes"];
      const { item, tab, detail } = featureTabForRoute(chain(names)) ?? {};
      assert.strictEqual(
        `${item?.id}/${tab?.id}`,
        "themes-and-components/themes",
        leaf
      );
      assert.true(detail, `${leaf} is a detail page`);
    }
  });

  test("a component's pages are details of the Components tab", function (assert) {
    const tabOf = (leaf, attributes) =>
      featureTabForRoute({
        ...chain([leaf, "adminCustomizeThemes"]),
        attributes,
      })?.tab.id;

    assert.strictEqual(
      tabOf("adminCustomizeThemes.show", { component: true }),
      "components"
    );
    assert.strictEqual(
      tabOf("adminCustomizeThemes.show", { component: false }),
      "themes"
    );
    assert.strictEqual(
      tabOf("adminCustomizeThemes.edit", { model: { component: true } }),
      "components"
    );
  });

  test("the page that edits a setting is a page under the setting's tab", function (assert) {
    PreloadStore.store("adminTabSettings", {
      "updates/experimental": { common: ["dsa_community_rules"] },
    });
    const found = (setting_name) =>
      featureTabForRoute(route("admin.schema", { setting_name }));
    const { item, tab, detail } = found("dsa_community_rules");

    assert.strictEqual(`${item.id}/${tab.id}`, "updates/experimental");
    assert.true(detail);
    assert.strictEqual(found("unplaced_setting"), undefined);
  });

  test("a tab with route models owns only those pages", function (assert) {
    const tabOf = (name, params) =>
      featureTabForRoute(route(name, params, route("adminWatchedWords")))?.tab
        .id;

    assert.strictEqual(
      tabOf("adminWatchedWords.action", { action_id: "censor" }),
      "censor"
    );
    assert.strictEqual(
      tabOf("adminWatchedWords.action", { action_id: "block" }),
      "block"
    );
  });

  test("a plugin page belongs to the tab with its plugin id", function (assert) {
    const tab = {
      id: "incoming-webhooks",
      route: "adminPlugins.show.discourse-chat-incoming-webhooks",
      routeModels: ["chat"],
    };
    const sections = [{ id: "talk", items: [{ id: "chat", tabs: [tab] }] }];
    const page = (pluginId) =>
      route(
        "adminPlugins.show.discourse-chat-incoming-webhooks.index",
        {},
        route(
          "adminPlugins.show.discourse-chat-incoming-webhooks",
          {},
          route("adminPlugins.show", { plugin_id: pluginId })
        )
      );

    assert.strictEqual(featureTabForRoute(page("chat"), sections)?.tab, tab);
    assert.strictEqual(
      featureTabForRoute(page("chat"), sections).route.name,
      "adminPlugins.show.discourse-chat-incoming-webhooks",
      "with the route that matched"
    );
    assert.strictEqual(featureTabForRoute(page("other"), sections), undefined);
  });

  test("a plugin's settings page belongs to its feature's Settings tab", function (assert) {
    const settings = (pluginId) =>
      route(
        "adminPlugins.show.settings",
        {},
        route("adminPlugins.show", { plugin_id: pluginId })
      );
    const sections = [
      {
        id: "ai",
        items: [
          { id: "models", plugin: "ai", tabs: [{ id: "list" }] },
          { id: "bot", plugin: "ai", tabs: [{ id: "a" }, { id: "settings" }] },
          { id: "tools", plugin: "flows", tabs: [{ id: "list" }] },
          { id: "keys", plugin: "flows", tabs: [{ id: "list" }] },
          { id: "logs", plugin: "logs", tabs: [{ id: "list" }] },
        ],
      },
      {
        id: "writing",
        items: [
          { id: "spam", plugin: "ai", tabs: [{ id: "settings" }] },
          { id: "flow", plugin: "flows", tabs: [{ id: "settings" }] },
          { id: "log-a", plugin: "logs", tabs: [{ id: "list" }] },
          { id: "log-b", plugin: "logs", tabs: [{ id: "list" }] },
          {
            id: "composer",
            tabs: [{ id: "editor" }, { id: "polls", plugin: "poll" }],
          },
        ],
      },
    ];
    const found = (pluginId) => {
      const { item, tab } = featureTabForRoute(settings(pluginId), sections);
      return `${item.id}/${tab.id}`;
    };

    assert.strictEqual(
      found("flows"),
      "flow/settings",
      "the feature with a Settings tab"
    );
    assert.strictEqual(
      found("ai"),
      "bot/settings",
      "of several, the one in the section with most features"
    );
    assert.strictEqual(
      found("logs"),
      "log-a/list",
      "without one, the first in the section with most features"
    );
    assert.strictEqual(found("poll"), "composer/polls", "a tab it adds");
    assert.strictEqual(
      featureTabForRoute(settings("other"), sections),
      undefined
    );
  });
});
