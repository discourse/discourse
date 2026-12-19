import { module, test } from "qunit";
import {
  featureTabForRoute,
  featureTabUrl,
} from "discourse/admin/lib/admin-ia-feature-route";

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

  test("detail pages belong to the tab they're reached from", function (assert) {
    for (const [names, expected] of DETAIL_PAGES) {
      const { item, tab } = featureTabForRoute(chain(names)) ?? {};
      assert.strictEqual(`${item?.id}/${tab?.id}`, expected, names[0]);
    }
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
        ],
      },
      {
        id: "writing",
        items: [
          { id: "spam", plugin: "ai", tabs: [{ id: "settings" }] },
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

    assert.strictEqual(found("ai"), "models/list", "most features' section");
    assert.strictEqual(found("poll"), "composer/polls", "a tab it adds");
    assert.strictEqual(
      featureTabForRoute(settings("other"), sections),
      undefined
    );
  });
});
