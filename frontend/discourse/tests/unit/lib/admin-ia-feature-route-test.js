import { module, test } from "qunit";
import {
  embeddedTabUrl,
  featureTabForRoute,
  featureTabUrl,
} from "discourse/admin/lib/admin-ia-feature-route";
import { adminIaForm, replacesPage } from "discourse/admin/lib/admin-ia-forms";
import { adminIaSections } from "discourse/admin/lib/admin-ia-registry";
import PreloadStore from "discourse/lib/preload-store";

const route = (name, params = {}, parent = null, queryParams = {}) => ({
  name,
  params,
  parent,
  queryParams,
});

// Leaf first, as Ember's RouteInfo parents.
const DETAIL_PAGES = [
  [["adminUser.index", "adminUser", "adminUsers"], "users/all-users"],
  [["adminBadge"], "badges/badges"],
  [
    [
      "adminCustomizeThemes.show.index",
      "adminCustomizeThemes.show",
      "adminCustomizeThemes",
    ],
    "themes/themes",
  ],
  [["adminApiKey"], "api-keys/api-keys"],
  [["adminWebHook"], "webhooks/settings"],
  [["adminMcpClient"], "mcp-server/oauth-clients"],
  [["adminMcpAccessEdit"], "mcp-server/access"],
  [["adminEmbeddingHost"], "embed-on-your-site/hosts"],
];

const chain = (names) =>
  names.reduceRight((parent, name) => route(name, {}, parent), null);

module("Unit | Lib | admin IA feature route", function () {
  test("today's page of an embedded tab opens the tab", function (assert) {
    for (const section of adminIaSections()) {
      for (const item of section.items) {
        for (const tab of item.tabs ?? []) {
          if (
            item.shortcut ||
            !tab.route ||
            !replacesPage(adminIaForm(item, tab))
          ) {
            continue;
          }
          const params = Object.fromEntries(
            (tab.routeModels ?? []).map((model, i) => [`p${i}`, model])
          );
          assert.strictEqual(
            embeddedTabUrl(route(tab.route, params)),
            featureTabUrl({ section, item, tab }),
            `${item.id}/${tab.id}`
          );
        }
      }
    }
    assert.strictEqual(
      embeddedTabUrl(route("adminApiKeys.index")),
      "/admin/features/api-keys/api-keys"
    );
  });

  test("today's email style editor opens the Appearance tab", function (assert) {
    const edit = (field_name) =>
      embeddedTabUrl(route("adminCustomizeEmailStyle.edit", { field_name }));

    assert.strictEqual(
      edit("html"),
      "/admin/features/email-settings/appearance"
    );
    assert.strictEqual(
      edit("css"),
      "/admin/features/email-settings/appearance?field=css"
    );
  });

  test("detail pages and filtered views stay on today's page", function (assert) {
    assert.strictEqual(
      embeddedTabUrl(route("adminUsersList.show", { filter: "new" })),
      undefined
    );
    assert.strictEqual(
      embeddedTabUrl(
        route("adminLogs.staffActionLogs", {}, null, { filters: "x" })
      ),
      undefined
    );
    assert.strictEqual(embeddedTabUrl(route("adminBadge")), undefined);
    assert.strictEqual(
      embeddedTabUrl(route("adminApiKeys.index", {}, null, { order: null })),
      "/admin/features/api-keys/api-keys",
      "unset query params don't count"
    );
  });

  test("detail pages belong to the tab they're reached from", function (assert) {
    for (const [names, expected] of DETAIL_PAGES) {
      const { item, tab } = featureTabForRoute(chain(names)) ?? {};
      assert.strictEqual(`${item?.id}/${tab?.id}`, expected, names[0]);
    }
  });

  test("a component's pages belong to Components, a theme's to Themes", function (assert) {
    const itemOf = (name, attributes) => {
      const page = route(name, {}, route("adminCustomizeThemes"));
      return featureTabForRoute({ ...page, attributes }).item.id;
    };

    assert.strictEqual(
      itemOf("adminCustomizeThemes.show", { component: true }),
      "components"
    );
    assert.strictEqual(
      itemOf("adminCustomizeThemes.show", { component: false }),
      "themes"
    );
    assert.strictEqual(
      itemOf("adminCustomizeThemes.edit", { model: { component: true } }),
      "components"
    );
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
          {
            id: "runs",
            plugin: "runs",
            tabs: [{ id: "list" }, { id: "advanced", hasSettings: true }],
          },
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
            tabs: [
              { id: "editor", plugins: ["footnote"] },
              { id: "polls", plugin: "poll" },
            ],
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
    assert.strictEqual(
      found("runs"),
      "runs/advanced",
      "without one, the feature's first tab with settings"
    );
    assert.strictEqual(found("poll"), "composer/polls", "a tab it adds");
    assert.strictEqual(
      found("footnote"),
      "composer/editor",
      "the tab holding its settings"
    );
    assert.false(
      featureTabForRoute(settings("poll"), sections).detail,
      "a tab it adds is its own page"
    );
    assert.true(
      featureTabForRoute(settings("footnote"), sections).detail,
      "a page under the tab holding its settings"
    );
    assert.strictEqual(
      featureTabForRoute(settings("other"), sections),
      undefined
    );
  });
});
