import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import sinon from "sinon";
import {
  registerCommandCenterAction,
  registerCommandCenterProvider,
} from "discourse/lib/command-center/registry";
import DiscourseURL from "discourse/lib/url";
import { addNavItem, clearNavItems } from "discourse/models/nav-item";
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
      if (route.startsWith("discovery.")) {
        return `/${route.slice("discovery.".length)}`;
      }
      if (route === "preferences.interface") {
        return `/u/${models[0]}/preferences/interface`;
      }
      return `/${route.replace(/\./g, "/")}`;
    });

    logIn(this.owner);
  });

  hooks.afterEach(function () {
    clearNavItems();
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

  test("prioritizes admin groups ahead of non-admin groups when on admin routes", function (assert) {
    const sampleItems = [
      { id: "action:a", label: "Action A", url: "/a", group: "actions" },
      { id: "nav:a", label: "Nav A", url: "/n", group: "navigation" },
      { id: "user:a", label: "Account A", url: "/u", group: "user" },
      { id: "cat:a", label: "Cat A", url: "/c/a", group: "categories" },
      { id: "tag:a", label: "Tag A", url: "/tag/a", group: "tags" },
      {
        id: "plugin:a",
        label: "Plugin A",
        url: "/p",
        group: "plugin-custom",
        groupLabel: "Plugin",
      },
      { id: "admin:a", label: "Admin A", url: "/admin/a", group: "admin" },
      {
        id: "report:a",
        label: "Report A",
        url: "/admin/reports/a",
        group: "reports",
      },
      {
        id: "setting:a",
        label: "Setting A",
        url: "/admin/config/a?filter=x",
        group: "admin_settings",
      },
    ];

    assert.deepEqual(
      groupItems(sampleItems).map((group) => group.key),
      [
        "actions",
        "navigation",
        "user",
        "categories",
        "tags",
        "plugin-custom",
        "admin",
        "reports",
        "admin_settings",
      ],
      "keeps default group ordering outside admin routes"
    );

    assert.deepEqual(
      groupItems(sampleItems, { isAdmin: true }).map((group) => group.key),
      [
        "admin",
        "reports",
        "admin_settings",
        "actions",
        "navigation",
        "user",
        "categories",
        "tags",
        "plugin-custom",
      ],
      "places admin, reports, and site settings ahead of other groups on admin routes"
    );
  });

  test("builds dynamic nav menu items from enabled routes and merges sidebar duplicates", function (assert) {
    const siteSettings = this.owner.lookup("service:site-settings");
    siteSettings.top_menu = "latest|new|unread|hot|top|bookmarks|categories";

    const site = this.owner.lookup("service:site");
    site.set("top_menu_items", [
      "latest",
      "new",
      "unread",
      "hot",
      "top",
      "bookmarks",
      "categories",
    ]);
    site.set("anonymous_top_menu_items", ["latest", "hot", "categories"]);

    const currentUser = this.owner.lookup("service:current-user");
    currentUser.set("sidebarSections", [
      {
        section_type: "community",
        title: "Community",
        links: [
          {
            segment: "primary",
            name: "Everything",
            value: "/latest",
            icon: "layer-group",
          },
        ],
      },
    ]);

    addNavItem({
      name: "custom-nav",
      displayName: "Custom Tab",
      href: "/custom-tab",
    });

    const context = buildContext(this.owner);
    const matchesFor = (query, customContext = context) =>
      getSyncItems({ query, context: customContext });

    assert.true(
      matchesFor("home").some(
        (item) => item.id === "nav:home" && item.url === "/"
      ),
      "includes Home item"
    );
    assert.true(
      matchesFor("latest").some(
        (item) => item.id === "nav:latest" && item.url === "/latest"
      ),
      "keeps Latest discovery item ahead of sidebar duplicate"
    );
    assert.true(
      matchesFor("topics").some(
        (item) => item.id === "nav:latest" && item.url === "/latest"
      ),
      "merges duplicate sidebar keywords so Topics matches Latest"
    );
    assert.true(
      matchesFor("new").some((item) => item.id === "nav:new"),
      "includes enabled New route"
    );
    assert.true(
      matchesFor("unread").some((item) => item.id === "nav:unread"),
      "includes Unread route when unified new is disabled"
    );
    assert.true(
      matchesFor("hot").some((item) => item.id === "nav:hot"),
      "includes enabled Hot route"
    );
    assert.true(
      matchesFor("bookmarks").some((item) => item.id === "nav:bookmarks"),
      "includes enabled Bookmarks route"
    );
    assert.true(
      matchesFor("custom tab").some(
        (item) =>
          item.id === "nav:extra:custom-nav" && item.url === "/custom-tab"
      ),
      "includes extra registered nav bar items"
    );

    updateCurrentUser({ unified_new_enabled: true });
    assert.false(
      matchesFor("unread", buildContext(this.owner)).some(
        (item) => item.id === "nav:unread"
      ),
      "excludes Unread when unified_new_enabled is true"
    );

    const anonContext = { ...buildContext(this.owner), currentUser: null };
    assert.false(
      matchesFor("new", anonContext).some((item) => item.id === "nav:new"),
      "restricts anonymous navigation items to anonymous_top_menu_items"
    );
    assert.true(
      matchesFor("hot", anonContext).some((item) => item.id === "nav:hot"),
      "keeps anonymous-allowed top menu items for visitors"
    );
  });
});
