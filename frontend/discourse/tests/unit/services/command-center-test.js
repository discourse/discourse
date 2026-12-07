import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import sinon from "sinon";
import {
  registerCommandCenterAction,
  registerCommandCenterProvider,
} from "discourse/lib/command-center/registry";
import DiscourseURL from "discourse/lib/url";
import {
  buildContext,
  executeItem,
  getAsyncItems,
  getRecentItems,
  getSyncItems,
  groupItems,
} from "discourse/static/command-center/engine";
import { resetAdminProviderCache } from "discourse/static/command-center/providers/admin-provider";
import adminSearchFixtures from "discourse/tests/fixtures/admin-search-fixtures";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import {
  logIn,
  updateCurrentUser,
} from "discourse/tests/helpers/qunit-helpers";

module("Unit | Service | command-center", function (hooks) {
  setupTest(hooks);

  hooks.beforeEach(function () {
    pretender.get("/u/search/users", () => response({ users: [], groups: [] }));

    this.owner
      .lookup("service:key-value-store")
      .remove("command-center-recents");

    const router = this.owner.lookup("service:router");
    sinon.stub(router, "urlFor").callsFake((route, ...models) => {
      if (route === "discovery.latest") {
        return "/latest";
      }
      if (route === "discovery.categories") {
        return "/categories";
      }
      if (route === "preferences.interface") {
        return `/u/${models[0]}/preferences/interface`;
      }
      return `/${route.replace(/\./g, "/")}`;
    });

    logIn(this.owner);
  });

  hooks.afterEach(function () {
    this.owner
      .lookup("service:key-value-store")
      .remove("command-center-recents");
  });

  test("lazily loads runtime bundle via service", async function (assert) {
    const commandCenter = this.owner.lookup("service:command-center");
    const runtime = await commandCenter.loadRuntime();

    assert.strictEqual(
      typeof runtime.CommandCenterModal,
      "function",
      "exports CommandCenterModal component from lazy runtime chunk"
    );
    assert.strictEqual(
      typeof runtime.getSyncItems,
      "function",
      "exports engine helpers from lazy runtime chunk"
    );
  });

  test("autodiscovers core routes, categories, tags, user nav, and actions in main flow", function (assert) {
    const siteSettings = this.owner.lookup("service:site-settings");
    siteSettings.tagging_enabled = true;

    const site = this.owner.lookup("service:site");
    site.set("categories", [
      { id: 1, name: "Support", slug: "support", color: "0088CC" },
    ]);
    site.set("top_tags", ["monkey"]);

    const context = buildContext(this.owner);

    const navMatches = getSyncItems({
      query: "categories",
      context,
    });
    assert.true(
      navMatches.some((item) => item.url === "/categories"),
      "discovers core categories route"
    );

    const categoryMatches = getSyncItems({
      query: "support",
      context,
    });
    assert.true(
      categoryMatches.some(
        (item) => item.id === "category:1" && item.color === "0088CC"
      ),
      "discovers categories directly in main flow"
    );

    const tagMatches = getSyncItems({
      query: "monkey",
      context,
    });
    assert.true(
      tagMatches.some((item) => item.id === "tag:monkey"),
      "discovers tags directly in main flow"
    );

    const userMatches = getSyncItems({
      query: "interface",
      context,
    });
    assert.true(
      userMatches.some((item) => item.url?.includes("/preferences/interface")),
      "discovers user preferences navigation links"
    );

    const commandMatches = getSyncItems({
      query: "keyboard shortcuts",
      context,
    });
    assert.true(
      commandMatches.some((item) => item.id === "action:keyboard-shortcuts"),
      "discovers global actions in main flow"
    );

    const logoutMatches = getSyncItems({
      query: "log out",
      context,
    });
    assert.true(
      logoutMatches.some((item) => item.id === "action:logout"),
      "discovers log out command directly in main flow"
    );
  });

  test("supports external providers and actions and lets specialized groups replace navigation duplicates", function (assert) {
    registerCommandCenterProvider({
      id: "custom-plugin-provider",
      modes: ["default"],
      getItems() {
        return [
          {
            id: "plugin:route-1",
            label: "Plugin custom route",
            url: "/custom-plugin",
            group: "plugin-group",
            groupLabel: "Custom Plugin",
          },
          {
            id: "plugin:dup-categories",
            label: "Duplicate categories",
            url: "/categories",
            group: "plugin-group",
          },
        ];
      },
    });

    registerCommandCenterAction({
      id: "plugin:custom-action",
      label: "Run plugin action",
      perform: () => {},
    });

    const context = buildContext(this.owner);
    const items = getSyncItems({
      query: "plugin",
      context,
    });

    assert.true(
      items.some((item) => item.id === "plugin:route-1"),
      "includes items from external provider"
    );
    assert.true(
      items.some((item) => item.id === "plugin:custom-action"),
      "includes external registered actions"
    );

    const grouped = groupItems([
      {
        id: "nav:categories",
        label: "Categories",
        url: "/categories",
        group: "navigation",
      },
      {
        id: "plugin:dup-categories",
        label: "Duplicate categories",
        url: "/categories",
        group: "plugin-group",
        groupLabel: "Custom Plugin",
      },
    ]);
    assert.strictEqual(
      grouped.flatMap((g) => g.items).length,
      1,
      "deduplicates navigation items with matching URLs"
    );
    assert.strictEqual(
      grouped[0].key,
      "plugin-group",
      "lets specialized group supersede generic navigation entry"
    );
    assert.strictEqual(grouped[0].items[0].id, "plugin:dup-categories");
  });

  test("surfaces admin reports only for admins, never for moderators or regular users", async function (assert) {
    let adminSearchCalls = 0;
    pretender.get("/admin/search/all.json", () => {
      adminSearchCalls++;
      return response(adminSearchFixtures["/admin/search/all.json"]);
    });

    resetAdminProviderCache();
    updateCurrentUser({ id: 9991, admin: false, moderator: true });
    const moderatorResults = await getAsyncItems({
      query: "logins",
      context: buildContext(this.owner),
    });
    assert.strictEqual(
      adminSearchCalls,
      0,
      "does not fetch /admin/search/all.json for moderators"
    );
    assert.false(
      moderatorResults.some((item) => item.group === "reports"),
      "does not return admin reports for moderators"
    );

    resetAdminProviderCache();
    updateCurrentUser({ id: 9992, admin: false, moderator: false });
    const userResults = await getAsyncItems({
      query: "logins",
      context: buildContext(this.owner),
    });
    assert.strictEqual(
      adminSearchCalls,
      0,
      "does not fetch /admin/search/all.json for regular users"
    );
    assert.false(
      userResults.some(
        (item) => item.group === "reports" || item.group === "admin"
      ),
      "does not return admin reports or pages for regular users"
    );

    resetAdminProviderCache();
    updateCurrentUser({ id: 19, admin: true, moderator: false });
    const adminResults = await getAsyncItems({
      query: "logins",
      context: buildContext(this.owner),
    });
    assert.strictEqual(adminSearchCalls, 1, "fetches admin search for admins");
    assert.true(
      adminResults.some(
        (item) =>
          item.group === "reports" && item.id === "admin:report:admin_logins"
      ),
      "returns matching report for admin user"
    );
  });

  test("records selections in frecency store and boosts ranking", async function (assert) {
    const routeStub = sinon.stub(DiscourseURL, "routeTo");
    const keyValueStore = this.owner.lookup("service:key-value-store");

    await executeItem(
      {
        id: "nav:categories",
        label: "Categories",
        url: "/categories",
        group: "navigation",
      },
      { owner: this.owner }
    );

    assert.true(
      routeStub.calledWith("/categories"),
      "navigates to URL item via DiscourseURL"
    );

    const recents = getRecentItems(keyValueStore);
    assert.strictEqual(
      recents[0]?.id,
      "nav:categories",
      "records navigated item in recent items"
    );

    const emptyDefaults = getSyncItems({
      query: "",
      context: buildContext(this.owner),
    });
    assert.true(
      emptyDefaults.some(
        (item) => item.group === "recent" && item.id === "nav:categories"
      ),
      "surfaces recent items when query is empty"
    );
  });
});
