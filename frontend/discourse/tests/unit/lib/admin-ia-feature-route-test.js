import { module, test } from "qunit";
import {
  embeddedTabUrl,
  featureTabForRoute,
  featureTabUrl,
} from "discourse/admin/lib/admin-ia-feature-route";
import { adminIaForm } from "discourse/admin/lib/admin-ia-forms";
import { adminIaSections } from "discourse/admin/lib/admin-ia-registry";
import {
  FEATURE_DETAIL_PAGES,
  featureDetailUrl,
  legacyDetailUrl,
} from "discourse/lib/admin-ia-detail-urls";

const route = (name, params = {}, parent = null, queryParams = {}) => ({
  name,
  params,
  parent,
  queryParams,
});

// Leaf first, as Ember's RouteInfo parents.
const DETAIL_PAGES = [
  [["adminUser.index", "adminUser", "adminUsers"], "users/all-users"],
  [["adminBadges.show", "adminBadges"], "badges/badges"],
  [
    [
      "adminCustomizeThemes.show.index",
      "adminCustomizeThemes.show",
      "adminCustomizeThemes",
    ],
    "themes-and-components/themes",
  ],
  [["adminApiKeys.show", "adminApiKeys"], "api-keys/api-keys"],
  [["adminWebHooks.show", "adminWebHooks"], "webhooks/settings"],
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
            !adminIaForm(item, tab)?.embedsPage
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
      "/admin/features/developers/api-keys/api-keys"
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
    assert.strictEqual(embeddedTabUrl(route("adminBadges.show")), undefined);
    assert.strictEqual(
      embeddedTabUrl(route("adminApiKeys.index", {}, null, { order: null })),
      "/admin/features/developers/api-keys/api-keys",
      "unset query params don't count"
    );
  });

  test("detail pages belong to the tab they're reached from", function (assert) {
    for (const [names, expected] of DETAIL_PAGES) {
      const { item, tab } = featureTabForRoute(chain(names)) ?? {};
      assert.strictEqual(`${item?.id}/${tab?.id}`, expected, names[0]);
    }
  });

  test("detail URLs read as children of their tab, and back", function (assert) {
    const recognize = () =>
      chain(["adminUser.index", "adminUser", "adminUsers"]);
    const legacy = "/admin/users/1/sam?tab=x";
    const feature = "/admin/features/people/users/all-users/1/sam?tab=x";

    assert.strictEqual(featureDetailUrl(legacy, recognize), feature);
    assert.strictEqual(legacyDetailUrl(feature), legacy);
  });

  test("other URLs are left alone", function (assert) {
    const usersList = () =>
      chain(["adminUsersList.show", "adminUsersList", "adminUsers"]);

    assert.strictEqual(
      featureDetailUrl("/admin/users/list/new", usersList),
      "/admin/users/list/new"
    );
    assert.strictEqual(featureDetailUrl("/t/1", usersList), "/t/1");
    for (const url of [
      "/admin/features/people/users/all-users",
      "/admin/features/appearance/users/all-users/1/sam",
      "/admin/features/people/users/nope/1/sam",
    ]) {
      assert.strictEqual(legacyDetailUrl(url), url);
    }
  });

  test("every detail page belongs to a registry tab", function (assert) {
    const tabs = adminIaSections().flatMap((section) =>
      section.items
        .filter((item) => !item.shortcut)
        .flatMap((item) =>
          (item.tabs ?? []).map((tab) => `${section.id}/${item.id}/${tab.id}`)
        )
    );
    for (const page of FEATURE_DETAIL_PAGES) {
      const url = featureDetailUrl(`${page.prefix}/1`, () => ({
        name: page.routes[0],
      }));
      assert.true(
        tabs.some((tab) => url.startsWith(`/admin/features/${tab}/`)),
        page.tab
      );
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
});
