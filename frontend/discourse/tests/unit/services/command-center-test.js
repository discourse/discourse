import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import sinon from "sinon";
import { resetCategoryTagSearchCache } from "discourse/lib/category-tag-search";
import {
  registerCommandCenterAction,
  registerCommandCenterProvider,
} from "discourse/lib/command-center/registry";
import { restoreBaseUri, setPrefix } from "discourse/lib/get-url";
import { withPluginApi } from "discourse/lib/plugin-api";
import {
  registerCustomCategoryLockIcon,
  registerCustomCategorySectionLinkPrefix,
  resetCustomCategoryLockIcon,
  resetCustomCategorySectionLinkPrefix,
} from "discourse/lib/sidebar/user/categories-section/category-section-link";
import { addUserNavSidebarLink } from "discourse/lib/sidebar/user-nav-sidebar";
import { resetTransformers } from "discourse/lib/transformer";
import DiscourseURL from "discourse/lib/url";
import { resetUserSearchCache } from "discourse/lib/user-search";
import Category from "discourse/models/category";
import { addNavItem, clearNavItems } from "discourse/models/nav-item";
import {
  buildContext,
  executeItem,
  filterStaleAsyncItems,
  getAsyncItems,
  getRecentItems,
  getSyncItems,
  groupItems,
  preloadProviders,
} from "discourse/static/command-center/engine";
import { MATCH_TIER } from "discourse/static/command-center/fuzzy-match";
import { resetAdminProviderCache } from "discourse/static/command-center/providers/admin-provider";
import {
  buildTagUrl,
  sanitizeCommandUrl,
  sanitizeHexColor,
  sanitizeImageUrl,
} from "discourse/static/command-center/url-utils";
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
      .removeKeys((key) => key.includes("command-center-recents"));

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
      .removeKeys((key) => key.includes("command-center-recents"));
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

    const recents = getRecentItems(
      keyValueStore,
      this.owner.lookup("service:current-user")
    );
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
        "navigation",
        "actions",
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
        "navigation",
        "actions",
        "user",
        "categories",
        "tags",
        "plugin-custom",
      ],
      "places admin, reports, and site settings ahead of other groups on admin routes"
    );
  });

  test("prioritizes groups containing prioritized items ahead of standard and admin groups", function (assert) {
    const sampleItems = [
      {
        id: "ctx:a",
        label: "Context A",
        url: "/t/1",
        group: "contextual",
      },
      {
        id: "recent:a",
        label: "Recent A",
        url: "/recent",
        group: "recent",
      },
      { id: "action:a", label: "Action A", url: "/a", group: "actions" },
      { id: "nav:a", label: "Nav A", url: "/n", group: "navigation" },
      { id: "admin:a", label: "Admin A", url: "/admin/a", group: "admin" },
      {
        id: "plugin:regular",
        label: "Regular Plugin",
        url: "/p",
        group: "plugin-regular",
        groupLabel: "Regular Plugin",
      },
      {
        id: "focus:action",
        label: "Focus Action",
        group: "plugin-focus",
        groupLabel: "Focused",
      },
      {
        id: "focus:item",
        label: "Focus Item",
        url: "/focus/1",
        group: "plugin-focus",
        groupLabel: "Focused",
        prioritized: true,
      },
    ];

    const grouped = groupItems(sampleItems);
    assert.deepEqual(
      grouped.map((group) => group.key),
      [
        "plugin-focus",
        "contextual",
        "recent",
        "navigation",
        "actions",
        "plugin-regular",
        "admin",
      ],
      "places group with prioritized items first ahead of core groups"
    );
    assert.deepEqual(
      grouped[0].items.map((item) => item.id),
      ["focus:item", "focus:action"],
      "places prioritized items ahead of non-prioritized items within the same group"
    );

    assert.deepEqual(
      groupItems(sampleItems, { isAdmin: true }).map((group) => group.key),
      [
        "plugin-focus",
        "contextual",
        "recent",
        "admin",
        "navigation",
        "actions",
        "plugin-regular",
      ],
      "places prioritized group ahead of admin group even on admin routes"
    );
  });

  test("lifts prioritized groups with a 6-item cap on empty queries and avoids duplicating them in recents", async function (assert) {
    sinon.stub(DiscourseURL, "routeTo");

    registerCommandCenterProvider({
      id: "focus-items-provider",
      modes: ["default"],
      getItems() {
        return [
          {
            id: "focus:action",
            label: "Focus Action",
            url: "/focus/action",
            group: "plugin-focus",
            groupLabel: "Focused",
          },
          ...Array.from({ length: 7 }, (_, index) => ({
            id: `focus:item-${index + 1}`,
            label: `Focus Item ${index + 1}`,
            url: `/focus/${index + 1}`,
            group: "plugin-focus",
            groupLabel: "Focused",
            prioritized: true,
          })),
        ];
      },
    });

    await executeItem(
      {
        id: "focus:item-1",
        label: "Focus Item 1",
        url: "/focus/1",
        group: "plugin-focus",
      },
      { owner: this.owner }
    );
    await executeItem(
      {
        id: "nav:categories",
        label: "Categories",
        url: "/categories",
        group: "navigation",
      },
      { owner: this.owner }
    );

    const emptyResults = getSyncItems({
      query: "",
      context: buildContext(this.owner),
    });

    const focusItems = emptyResults.filter(
      (item) => item.group === "plugin-focus"
    );
    assert.strictEqual(
      focusItems.length,
      6,
      "caps prioritized non-core group at 6 items on empty queries"
    );
    assert.true(
      focusItems.every((item) => item.prioritized),
      "prefers prioritized items over non-prioritized items within the group"
    );

    const grouped = groupItems(emptyResults);
    assert.strictEqual(
      grouped[0]?.key,
      "plugin-focus",
      "places prioritized group first on empty queries"
    );
    assert.false(
      emptyResults.some(
        (item) => item.group === "recent" && item.id === "focus:item-1"
      ),
      "omits items already shown in the prioritized group from recents"
    );

    const recentCategories = emptyResults.find(
      (item) => item.group === "recent" && item.id === "nav:categories"
    );
    assert.true(
      Boolean(recentCategories),
      "keeps non-prioritized recent items"
    );
    assert.false(
      recentCategories.prioritized,
      "does not carry prioritized flag onto recent group items"
    );
  });

  test("boosts scores for prioritized items in sync and async searches", async function (assert) {
    registerCommandCenterProvider({
      id: "boost-sync-provider",
      modes: ["default"],
      getItems() {
        return [
          {
            id: "sync:normal",
            label: "Alpha Entry",
            url: "/alpha-normal",
            group: "plugin-alpha",
            groupLabel: "Alpha",
          },
          {
            id: "sync:prioritized",
            label: "Alpha Entry",
            url: "/alpha-prioritized",
            group: "plugin-alpha",
            groupLabel: "Alpha",
            prioritized: true,
          },
        ];
      },
    });

    const syncResults = getSyncItems({
      query: "alpha",
      context: buildContext(this.owner),
    });
    const normalSync = syncResults.find((item) => item.id === "sync:normal");
    const prioritizedSync = syncResults.find(
      (item) => item.id === "sync:prioritized"
    );
    assert.strictEqual(
      prioritizedSync.score - normalSync.score,
      20,
      "adds +20 score boost for prioritized sync items"
    );

    registerCommandCenterProvider({
      id: "boost-async-provider",
      async: true,
      modes: ["default"],
      async getItems() {
        return [
          {
            id: "async:normal",
            label: "Beta Entry",
            url: "/beta-normal",
            group: "plugin-beta",
            groupLabel: "Beta",
          },
          {
            id: "async:prioritized",
            label: "Beta Entry",
            url: "/beta-prioritized",
            group: "plugin-beta",
            groupLabel: "Beta",
            prioritized: true,
          },
        ];
      },
    });

    const asyncResults = await getAsyncItems({
      query: "beta",
      context: buildContext(this.owner),
    });
    const normalAsync = asyncResults.find((item) => item.id === "async:normal");
    const prioritizedAsync = asyncResults.find(
      (item) => item.id === "async:prioritized"
    );
    assert.strictEqual(
      prioritizedAsync.score - normalAsync.score,
      20,
      "adds +20 score boost for prioritized async items"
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

  test("rejects unsafe URL schemes across providers, recents, and execution", async function (assert) {
    const scriptUrl = ["javascript", "alert(1)"].join(":");

    assert.strictEqual(
      sanitizeCommandUrl(scriptUrl),
      null,
      "rejects script URLs"
    );
    assert.strictEqual(
      sanitizeCommandUrl("data:text/html,<script>"),
      null,
      "rejects data: URLs"
    );
    assert.strictEqual(
      sanitizeCommandUrl("//evil.example/path"),
      null,
      "rejects protocol-relative URLs"
    );
    assert.strictEqual(
      sanitizeCommandUrl("/\\evil.example/path"),
      null,
      "rejects backslash-prefixed paths"
    );
    assert.strictEqual(
      sanitizeCommandUrl("https://example.com/path"),
      "https://example.com/path",
      "allows https URLs"
    );
    assert.strictEqual(
      sanitizeCommandUrl("/latest"),
      "/latest",
      "allows site-relative paths"
    );

    const site = this.owner.lookup("service:site");
    const currentUser = this.owner.lookup("service:current-user");
    currentUser.set("sidebarSections", [
      {
        title: "Custom",
        links: [
          { name: "Unsafe JS", value: scriptUrl },
          { name: "Safe Path", value: "/top" },
        ],
      },
    ]);
    site.set("categories", []);

    registerCommandCenterProvider({
      id: "unsafe-submenu",
      async: false,
      modes: ["default"],
      getItems() {
        return [
          {
            id: "submenu:mixed",
            label: "Unsafe Mixed Menu",
            group: "actions",
            children: [
              { id: "child:bad", label: "Bad Child", url: scriptUrl },
              { id: "child:good", label: "Good Child", url: "/latest" },
            ],
          },
          {
            id: "submenu:all-bad",
            label: "Unsafe Empty Menu",
            group: "actions",
            children: [
              { id: "child:only-bad", label: "Only Bad", url: scriptUrl },
            ],
          },
        ];
      },
    });

    const syncItems = getSyncItems({
      query: "unsafe",
      context: buildContext(this.owner),
    });
    assert.false(
      syncItems.some((item) => item.label === "Unsafe JS"),
      "drops sidebar link with unsafe URL"
    );
    const mixedSubmenu = syncItems.find((item) => item.id === "submenu:mixed");
    assert.strictEqual(
      mixedSubmenu?.children.length,
      1,
      "retains only safe child entries inside submenu items"
    );
    assert.strictEqual(
      mixedSubmenu?.children[0]?.id,
      "child:good",
      "preserves the safe submenu child"
    );
    assert.false(
      syncItems.some((item) => item.id === "submenu:all-bad"),
      "drops submenu items when all children have unsafe URLs"
    );

    registerCommandCenterProvider({
      id: "unsafe-async",
      async: true,
      modes: ["default"],
      getItems() {
        return [
          {
            id: "unsafe:data",
            label: "Unsafe Data",
            url: "data:text/html,hi",
            group: "topics",
          },
        ];
      },
    });
    const asyncItems = await getAsyncItems({
      query: "unsafe",
      context: buildContext(this.owner),
    });
    assert.false(
      asyncItems.some((item) => item.id === "unsafe:data"),
      "drops async item with unsafe data: URL"
    );

    const routeStub = sinon.stub(DiscourseURL, "routeTo");
    const openStub = sinon.stub(window, "open");
    try {
      await executeItem(
        {
          id: "unsafe:exec",
          label: "Evil",
          url: scriptUrl,
          group: "navigation",
        },
        { owner: this.owner }
      );
      await executeItem(
        {
          id: "unsafe:tab",
          label: "Evil Tab",
          url: scriptUrl,
          group: "navigation",
        },
        { owner: this.owner, newTab: true }
      );
      assert.false(
        routeStub.called,
        "never routes to an unsafe destination URL"
      );
      assert.false(
        openStub.called,
        "never opens a new tab with an unsafe destination URL"
      );
    } finally {
      openStub.restore();
    }
  });

  test("namespaces recents per identity and drops unauthorized or private metadata", async function (assert) {
    sinon.stub(DiscourseURL, "routeTo");
    const site = this.owner.lookup("service:site");
    site.set("categories", [
      { id: 42, name: "Secret Crew", slug: "secret-crew", color: "AA0000" },
    ]);

    updateCurrentUser({ id: 101, admin: true, staff: true });
    await executeItem(
      {
        id: "admin:page:admin_backups",
        label: "Secret Backups Title",
        subtitle: "Private subtitle",
        url: "/admin/backups",
        group: "admin",
      },
      { owner: this.owner }
    );
    await executeItem(
      {
        id: "category:42",
        label: "Secret Crew",
        url: "/c/secret-crew/42",
        group: "categories",
      },
      { owner: this.owner }
    );

    const rawStored = JSON.stringify(
      Object.keys(localStorage)
        .filter((key) => key.includes("command-center-recents"))
        .map((key) => localStorage.getItem(key))
    );
    assert.false(
      rawStored.includes("Secret Backups Title"),
      "does not persist private item labels in browser storage"
    );

    const user101Recents = getSyncItems({
      query: "",
      context: buildContext(this.owner),
    }).filter((item) => item.group === "recent");
    assert.true(
      user101Recents.some((item) => item.id === "admin:page:admin_backups"),
      "resolves authorized recent item for user 101"
    );

    // Simulate switching account (e.g., impersonation without logout).
    updateCurrentUser({ id: 202, admin: true, staff: true });
    const user202Recents = getSyncItems({
      query: "",
      context: buildContext(this.owner),
    }).filter((item) => item.group === "recent");
    assert.strictEqual(
      user202Recents.length,
      0,
      "isolates recent history across distinct user identities"
    );

    // Same user loses admin privileges and category visibility.
    updateCurrentUser({ id: 101, admin: false, staff: false });
    site.set("categories", []);
    const downgradedRecents = getSyncItems({
      query: "",
      context: buildContext(this.owner),
    }).filter((item) => item.group === "recent");
    assert.false(
      downgradedRecents.some((item) => item.id === "admin:page:admin_backups"),
      "drops recent admin item when current user loses permission"
    );
    assert.false(
      downgradedRecents.some((item) => item.id === "category:42"),
      "drops recent category item when category is no longer accessible"
    );
  });

  test("builds canonical tag URLs and honors active category and subfolder prefixes", async function (assert) {
    assert.strictEqual(
      buildTagUrl({ id: 7, name: "C++", slug: "cpp" }),
      "/tag/cpp/7",
      "builds canonical /tag/<slug>/<id> URL when id is available"
    );
    assert.strictEqual(
      buildTagUrl({ name: "C++", slug: "cpp" }),
      "/tag/C%2B%2B",
      "falls back to tag name instead of slug when id is absent"
    );

    const siteSettings = this.owner.lookup("service:site-settings");
    siteSettings.tagging_enabled = true;
    const site = this.owner.lookup("service:site");
    site.set("top_tags", [{ id: 99, name: "DiffName", slug: "99-tag" }]);

    const tagMatches = getSyncItems({
      query: "diffname",
      context: buildContext(this.owner),
    });
    assert.strictEqual(
      tagMatches.find((item) => item.id === "tag:DiffName")?.url,
      "/tag/99-tag/99",
      "uses canonical tag URL for object sidebar/top tags"
    );

    addNavItem({
      name: "votes",
      displayName: "Votes",
      customFilter: (category) => category?.id === 5,
      customHref: (category) => `/c/${category.slug}/${category.id}/l/votes`,
    });
    addUserNavSidebarLink("preferences", {
      name: "custom-pref",
      text: "Custom Pref",
      href: "/my/preferences/custom",
    });

    try {
      setPrefix("/forum");
      const baseContext = buildContext(this.owner);
      const supportCategory = Category.create({
        id: 5,
        name: "Support",
        slug: "support",
        permission: 1,
      });

      const globalNav = getSyncItems({ query: "votes", context: baseContext });
      assert.false(
        globalNav.some((item) => item.id === "nav:extra:votes"),
        "omits category-specific extra nav items outside that category"
      );

      const categoryNav = getSyncItems({
        query: "votes",
        context: { ...baseContext, category: supportCategory },
      });
      assert.strictEqual(
        categoryNav.find((item) => item.id === "nav:extra:votes")?.url,
        "/forum/c/support/5/l/votes",
        "includes active category extra nav item with subfolder prefix"
      );

      const userPrefMatches = getSyncItems({
        query: "Custom Pref",
        context: buildContext(this.owner),
      });
      assert.strictEqual(
        userPrefMatches.find((item) => item.label.includes("Custom Pref"))?.url,
        "/forum/my/preferences/custom",
        "prefixes user-nav href links with subfolder base URI"
      );
    } finally {
      setPrefix("");
      restoreBaseUri();
    }
  });

  test("checks category write and target PM permissions on contextual actions", function (assert) {
    updateCurrentUser({
      id: 19,
      can_create_topic: true,
      can_send_private_messages: true,
    });
    const baseContext = buildContext(this.owner);

    const readOnlyCategory = Category.create({
      id: 10,
      name: "Announcements",
      slug: "announcements",
      permission: 2,
    });
    const writableCategory = Category.create({
      id: 11,
      name: "Discussion",
      slug: "discussion",
      permission: 1,
    });

    assert.false(
      getSyncItems({
        query: "new topic",
        context: { ...baseContext, category: readOnlyCategory },
      }).some((item) => item.id === "category:new-topic:10"),
      "hides New topic in category when user cannot create topics in that category"
    );
    assert.true(
      getSyncItems({
        query: "new topic",
        context: { ...baseContext, category: writableCategory },
      }).some((item) => item.id === "category:new-topic:11"),
      "shows New topic in category when category allows topic creation"
    );

    assert.false(
      getSyncItems({
        query: "message",
        context: {
          ...baseContext,
          user: {
            id: 50,
            username: "lockeduser",
            can_send_private_message_to_user: false,
          },
        },
      }).some((item) => item.id === "user:message:lockeduser"),
      "hides Message user action when target blocks PMs"
    );
    assert.true(
      getSyncItems({
        query: "message",
        context: {
          ...baseContext,
          user: {
            id: 51,
            username: "openuser",
            can_send_private_message_to_user: true,
          },
        },
      }).some((item) => item.id === "user:message:openuser"),
      "shows Message user action when target allows PMs"
    );
  });

  test("isolates throwing external actions and synchronous async provider errors", async function (assert) {
    registerCommandCenterAction({
      id: "broken:action",
      label: "Broken Sync Action",
      condition() {
        throw new Error("boom in condition");
      },
      perform: () => {},
    });
    registerCommandCenterAction({
      id: "healthy:action",
      label: "Healthy Sync Action",
      perform: () => {},
    });

    const syncResults = getSyncItems({
      query: "healthy sync",
      context: buildContext(this.owner),
    });
    assert.true(
      syncResults.some((item) => item.id === "healthy:action"),
      "keeps healthy external actions when a sibling condition throws"
    );

    registerCommandCenterProvider({
      id: "broken-async-sync-throw",
      async: true,
      modes: ["default"],
      getItems() {
        throw new Error("synchronous throw in async provider");
      },
    });
    registerCommandCenterProvider({
      id: "healthy-async",
      async: true,
      modes: ["default"],
      async getItems() {
        return [
          {
            id: "healthy:async-item",
            label: "Healthy Async Item",
            url: "/healthy",
            group: "topics",
          },
        ];
      },
    });

    const asyncResults = await getAsyncItems({
      query: "healthy",
      context: buildContext(this.owner),
    });
    assert.true(
      asyncResults.some((item) => item.id === "healthy:async-item"),
      "keeps healthy async provider results when another throws synchronously"
    );
  });

  test("sanitizes item prefix fields including hex colors and image URLs", function (assert) {
    const scriptUrl = ["javascript", "alert(1)"].join(":");

    assert.strictEqual(
      sanitizeHexColor("0088cc"),
      "#0088cc",
      "normalizes 6-digit hex colors with leading hash"
    );
    assert.strictEqual(
      sanitizeHexColor(" #fff "),
      "#fff",
      "normalizes trimmed 3-digit hex colors"
    );
    assert.strictEqual(
      sanitizeHexColor("red"),
      null,
      "rejects non-hex color names"
    );
    assert.strictEqual(
      sanitizeImageUrl("/uploads/avatar.png"),
      "/uploads/avatar.png",
      "allows relative image URLs"
    );
    assert.strictEqual(
      sanitizeImageUrl("https://cdn.example.com/a.png"),
      "https://cdn.example.com/a.png",
      "allows https image URLs"
    );
    assert.strictEqual(
      sanitizeImageUrl("//cdn.example.com/a.png"),
      "//cdn.example.com/a.png",
      "allows protocol-relative CDN image URLs"
    );
    assert.strictEqual(
      sanitizeImageUrl(scriptUrl),
      null,
      "rejects script image URLs"
    );
    assert.strictEqual(
      sanitizeImageUrl("data:image/svg+xml,<svg>"),
      null,
      "rejects data image URLs"
    );

    registerCommandCenterProvider({
      id: "prefix-sanitization",
      modes: ["default"],
      getItems() {
        return [
          {
            id: "prefix:valid-icon",
            label: "Prefix Valid Icon",
            url: "/valid-icon",
            group: "plugin-prefix",
            prefixType: "icon",
            prefixValue: "comments",
            prefixColor: "0088cc",
            prefixBadge: "lock",
            prefixActive: true,
          },
          {
            id: "prefix:bad-color",
            label: "Prefix Bad Color",
            url: "/bad-color",
            group: "plugin-prefix",
            prefixType: "icon",
            prefixValue: "comments",
            prefixColor: "rgb(1, 2, 3)",
          },
          {
            id: "prefix:valid-image",
            label: "Prefix Valid Image",
            url: "/valid-image",
            group: "plugin-prefix",
            prefixType: "image",
            prefixValue: "//cdn.example.com/avatar.png",
            prefixActive: true,
          },
          {
            id: "prefix:unsafe-image",
            label: "Prefix Unsafe Image",
            url: "/unsafe-image",
            group: "plugin-prefix",
            icon: "user",
            prefixType: "image",
            prefixValue: "data:text/html,<script>",
            prefixBadge: "lock",
            prefixActive: true,
          },
          {
            id: "prefix:unknown-type",
            label: "Prefix Unknown Type",
            url: "/unknown-type",
            group: "plugin-prefix",
            prefixType: "script",
            prefixValue: "evil",
            prefixColor: "0088cc",
          },
        ];
      },
    });

    const items = getSyncItems({
      query: "prefix",
      context: buildContext(this.owner),
    });

    const validIcon = items.find((item) => item.id === "prefix:valid-icon");
    assert.strictEqual(
      validIcon.prefixColor,
      "#0088cc",
      "normalizes hex prefixColor on icon items"
    );
    assert.strictEqual(
      validIcon.prefixBadge,
      "lock",
      "preserves prefixBadge on valid prefix items"
    );
    assert.strictEqual(
      validIcon.prefixActive,
      undefined,
      "ignores prefixActive on non-image prefix items"
    );

    const badColor = items.find((item) => item.id === "prefix:bad-color");
    assert.strictEqual(
      badColor.prefixColor,
      undefined,
      "strips invalid prefixColor values"
    );

    const validImage = items.find((item) => item.id === "prefix:valid-image");
    assert.strictEqual(
      validImage.prefixValue,
      "//cdn.example.com/avatar.png",
      "preserves safe protocol-relative image URL"
    );
    assert.true(
      validImage.prefixActive,
      "preserves prefixActive on image prefix items"
    );

    const unsafeImage = items.find((item) => item.id === "prefix:unsafe-image");
    assert.strictEqual(
      unsafeImage.prefixType,
      undefined,
      "strips prefixType when image URL is unsafe"
    );
    assert.strictEqual(
      unsafeImage.prefixValue,
      undefined,
      "strips unsafe image URL value"
    );
    assert.strictEqual(
      unsafeImage.icon,
      "user",
      "preserves fallback icon when prefix fields are stripped"
    );

    const unknownType = items.find((item) => item.id === "prefix:unknown-type");
    assert.strictEqual(
      unknownType.prefixType,
      undefined,
      "strips unknown prefixType values"
    );
    assert.strictEqual(
      unknownType.prefixColor,
      undefined,
      "strips prefixColor when prefixType is invalid"
    );
  });

  test("pins Home, Admin, Latest, New, Categories first in navigation on empty queries", function (assert) {
    const siteSettings = this.owner.lookup("service:site-settings");
    siteSettings.top_menu = "latest|new|unread|hot|top|categories";

    const site = this.owner.lookup("service:site");
    site.set("top_menu_items", [
      "latest",
      "new",
      "unread",
      "hot",
      "top",
      "categories",
    ]);

    updateCurrentUser({ id: 410, admin: true, moderator: false });
    const staffGroups = groupItems(
      getSyncItems({ query: "", context: buildContext(this.owner) })
    );
    const staffGroupKeys = staffGroups.map((group) => group.key);
    const staffNavIndex = staffGroupKeys.indexOf("navigation");
    const staffActionsIndex = staffGroupKeys.indexOf("actions");

    assert.notStrictEqual(staffNavIndex, -1, "includes navigation group");
    assert.notStrictEqual(staffActionsIndex, -1, "includes actions group");
    assert.true(
      staffNavIndex < staffActionsIndex,
      "places navigation group ahead of actions group on empty queries"
    );

    const staffNavGroup = staffGroups[staffNavIndex];
    assert.deepEqual(
      staffNavGroup.items.slice(0, 5).map((item) => item.id),
      ["nav:home", "nav:admin", "nav:latest", "nav:new", "nav:categories"],
      "pins Home, Admin, Latest, New, and Categories inside the empty-query cap"
    );

    const adminNavItem = staffNavGroup.items.find(
      (item) => item.id === "nav:admin"
    );
    assert.strictEqual(
      adminNavItem.label,
      "Admin",
      "labels pinned Admin navigation item as Admin"
    );
    assert.strictEqual(
      adminNavItem.subtitle,
      undefined,
      "avoids repeating Admin as a subtitle on nav:admin"
    );

    updateCurrentUser({ id: 411, admin: false, moderator: false });
    const userItems = getSyncItems({
      query: "",
      context: buildContext(this.owner),
    });
    const userGroups = groupItems(userItems);
    const userNavGroup = userGroups.find((group) => group.key === "navigation");

    assert.false(
      userItems.some((item) => item.id === "nav:admin"),
      "omits Admin navigation item for non-staff users"
    );
    assert.deepEqual(
      userNavGroup.items.slice(0, 4).map((item) => item.id),
      ["nav:home", "nav:latest", "nav:new", "nav:categories"],
      "pins Home, Latest, New, and Categories first for non-staff users"
    );
  });

  test("preserves primaryNav Admin in navigation on forum routes while preferring admin dashboard on admin routes", function (assert) {
    const adminSharedUrlItems = [
      {
        id: "nav:admin",
        label: "Admin",
        url: "/admin",
        group: "navigation",
        primaryNav: true,
      },
      {
        id: "admin:page:admin_home",
        label: "Dashboard",
        url: "/admin",
        group: "admin",
      },
      {
        id: "nav:home",
        label: "Home",
        url: "/",
        group: "navigation",
        primaryNav: true,
      },
    ];

    const forumGroups = groupItems(adminSharedUrlItems, { isAdmin: false });
    const forumNavGroup = forumGroups.find(
      (group) => group.key === "navigation"
    );
    const forumAdminGroup = forumGroups.find((group) => group.key === "admin");

    assert.true(
      forumNavGroup.items.some((item) => item.id === "nav:admin"),
      "keeps primaryNav Admin item inside navigation outside admin routes"
    );
    assert.strictEqual(
      forumAdminGroup,
      undefined,
      "deduplicates duplicate /admin dashboard entry outside admin routes"
    );

    const adminRouteGroups = groupItems(adminSharedUrlItems, { isAdmin: true });
    const adminRouteNavGroup = adminRouteGroups.find(
      (group) => group.key === "navigation"
    );
    const adminRouteAdminGroup = adminRouteGroups.find(
      (group) => group.key === "admin"
    );

    assert.true(
      adminRouteAdminGroup.items.some(
        (item) => item.id === "admin:page:admin_home"
      ),
      "keeps admin dashboard inside admin group on admin routes"
    );
    assert.false(
      adminRouteNavGroup.items.some((item) => item.id === "nav:admin"),
      "deduplicates nav:admin in favor of admin dashboard on admin routes"
    );
  });

  test("boosts primaryNav items in search scoring and orders navigation before actions", function (assert) {
    registerCommandCenterProvider({
      id: "primary-nav-score-test",
      modes: ["default"],
      getItems(query) {
        if (!query.includes("primaryboost")) {
          return [];
        }

        return [
          {
            id: "nav:primaryboost-secondary",
            label: "Primaryboost Entry",
            url: "/primaryboost-secondary",
            group: "navigation",
          },
          {
            id: "admin:primaryboost",
            label: "Primaryboost Entry",
            url: "/admin/primaryboost",
            group: "admin",
          },
          {
            id: "nav:primaryboost-primary",
            label: "Primaryboost Entry",
            url: "/primaryboost-primary",
            group: "navigation",
            primaryNav: true,
          },
          {
            id: "ctx:primaryboost",
            label: "Primaryboost Entry",
            url: "/primaryboost-contextual",
            group: "contextual",
          },
        ];
      },
    });

    const context = buildContext(this.owner);
    const boostResults = getSyncItems({
      query: "primaryboost",
      context: { ...context, isAdmin: true },
    });
    const secondaryItem = boostResults.find(
      (item) => item.id === "nav:primaryboost-secondary"
    );
    const adminItem = boostResults.find(
      (item) => item.id === "admin:primaryboost"
    );
    const primaryItem = boostResults.find(
      (item) => item.id === "nav:primaryboost-primary"
    );
    const contextualItem = boostResults.find(
      (item) => item.id === "ctx:primaryboost"
    );

    assert.strictEqual(
      adminItem.score - secondaryItem.score,
      10,
      "adds +10 score bonus for admin items on admin routes"
    );
    assert.strictEqual(
      primaryItem.score - secondaryItem.score,
      15,
      "adds +15 score bonus for primaryNav items"
    );
    assert.strictEqual(
      contextualItem.score - secondaryItem.score,
      20,
      "adds +20 score bonus for contextual items"
    );
    assert.true(
      primaryItem.score > adminItem.score,
      "ranks primaryNav above admin when searching"
    );
    assert.true(
      primaryItem.score < contextualItem.score,
      "ranks primaryNav below contextual when searching"
    );

    const newResults = getSyncItems({ query: "new", context });
    const groupedNew = groupItems(newResults);
    const groupKeys = groupedNew.map((group) => group.key);
    const navigationIndex = groupKeys.indexOf("navigation");
    const actionsIndex = groupKeys.indexOf("actions");

    assert.notStrictEqual(navigationIndex, -1, "includes navigation matches");
    assert.notStrictEqual(actionsIndex, -1, "includes action matches");
    assert.true(
      navigationIndex < actionsIndex,
      "orders navigation matches ahead of actions when searching"
    );
    assert.strictEqual(
      groupedNew[navigationIndex].items[0].id,
      "nav:new",
      "ranks primary nav:new first inside navigation for query 'new'"
    );
  });

  test("promotes groups with direct matches ahead of partial admin matches and caps topics at word tier", async function (assert) {
    resetUserSearchCache();
    updateCurrentUser({ id: 500, admin: true, moderator: false });

    pretender.get("/u/search/users", () =>
      response({
        users: [
          {
            id: 77,
            username: "elena",
            name: "Elena Rossi",
            avatar_template:
              "/letter_avatar_proxy/v4/letter/e/8c91f0/{size}.png",
          },
        ],
        groups: [],
      })
    );
    pretender.get("/search/query", () =>
      response({
        posts: [],
        topics: [
          {
            id: 901,
            title: "Elena onboarding guide",
            fancy_title: "Elena onboarding guide",
            slug: "elena-onboarding-guide",
          },
        ],
        users: [],
        groups: [],
      })
    );

    const context = buildContext(this.owner);
    const asyncResults = await getAsyncItems({ query: "elena", context });
    const topicResult = asyncResults.find((item) => item.id === "topic:901");
    const userResult = asyncResults.find((item) => item.id === "user:elena");

    assert.strictEqual(
      userResult.matchTier,
      MATCH_TIER.DIRECT,
      "assigns DIRECT matchTier to exact username match"
    );
    assert.strictEqual(
      topicResult.matchTier,
      MATCH_TIER.WORD,
      "caps topic prefix matches at WORD matchTier"
    );

    const grouped = groupItems([
      {
        id: "admin_settings:partial",
        label: "Elena helper text",
        keywords: ["elena"],
        url: "/admin/config/x",
        group: "admin_settings",
        score: 600,
        matchTier: MATCH_TIER.PARTIAL,
      },
      {
        id: "admin:partial",
        label: "Helena page",
        url: "/admin/helena",
        group: "admin",
        score: 1400,
        matchTier: MATCH_TIER.PARTIAL,
      },
      ...asyncResults,
    ]);

    const keys = grouped.map((group) => group.key);
    assert.strictEqual(
      keys[0],
      "users",
      "places direct user match ahead of topic and partial admin groups"
    );
    assert.true(
      keys.indexOf("topics") < keys.indexOf("admin"),
      "keeps word-tier topic match ahead of partial admin match"
    );
    assert.strictEqual(
      keys[keys.length - 1],
      "search",
      "keeps search fallback pinned last regardless of matchTier"
    );

    const tiedGroups = groupItems([
      {
        id: "action:new-topic",
        label: "New topic",
        url: "/new-topic",
        group: "actions",
        matchTier: MATCH_TIER.DIRECT,
      },
      {
        id: "nav:new",
        label: "New",
        url: "/new",
        group: "navigation",
        matchTier: MATCH_TIER.DIRECT,
      },
    ]);
    assert.deepEqual(
      tiedGroups.map((group) => group.key),
      ["navigation", "actions"],
      "uses GROUP_ORDER as tie-breaker when match tiers are equal"
    );
  });

  test("builds drill-down quick actions for users and groups and supports entity-actions transformer", async function (assert) {
    resetUserSearchCache();
    updateCurrentUser({
      id: 1,
      username: "adminuser",
      admin: true,
      moderator: false,
      can_send_private_messages: true,
    });

    pretender.get("/u/search/users", () =>
      response({
        users: [
          {
            id: 42,
            username: "elena",
            name: "Elena Rossi",
            avatar_template:
              "/letter_avatar_proxy/v4/letter/e/8c91f0/{size}.png",
          },
        ],
        groups: [
          {
            id: 10,
            name: "team-elena",
            full_name: "Team Elena",
            messageable: true,
          },
          {
            id: 11,
            name: "elena-admins-only",
            full_name: "Elena Admins Only",
            messageable: false,
          },
        ],
      })
    );
    pretender.get("/search/query", () =>
      response({ posts: [], topics: [], users: [], groups: [] })
    );

    const context = buildContext(this.owner);
    const pmSpy = sinon.stub(context.composer, "open");

    try {
      withPluginApi((api) => {
        api.registerValueTransformer(
          "command-center-entity-actions",
          ({ value, context: transformerContext }) => {
            if (transformerContext.type === "user") {
              return [
                ...value,
                {
                  id: `custom:user:${transformerContext.entity.username}`,
                  label: "Custom user action",
                  url: `/custom/${transformerContext.entity.username}`,
                },
              ];
            }
            return value;
          }
        );
      });

      const items = await getAsyncItems({ query: "elena", context });
      const userItem = items.find((item) => item.id === "user:elena");
      const groupItem = items.find((item) => item.id === "group:team-elena");

      assert.strictEqual(
        userItem.url,
        undefined,
        "uses drill-down children rather than direct url when user has multiple quick actions"
      );
      assert.strictEqual(
        userItem.prefixType,
        "image",
        "attaches user avatar as image prefix"
      );
      assert.deepEqual(
        userItem.children.map((child) => child.id),
        [
          "user:profile:elena",
          "user:message:elena",
          "user:admin:elena",
          "custom:user:elena",
        ],
        "includes profile, PM, admin profile, and transformed actions on user item"
      );
      assert.strictEqual(
        userItem.children.find((child) => child.id === "user:admin:elena").url,
        "/admin/users/42/elena",
        "builds admin user URL from returned user id and username"
      );

      await userItem.children
        .find((child) => child.id === "user:message:elena")
        .perform();
      assert.true(
        pmSpy.calledOnceWithMatch({ recipients: "elena" }),
        "passes user recipient to composer.open"
      );
      assert.strictEqual(
        pmSpy.firstCall.args[0].hasGroups,
        undefined,
        "does not set hasGroups for individual user PM"
      );

      assert.strictEqual(
        groupItem.url,
        undefined,
        "uses drill-down children for group with multiple quick actions"
      );
      assert.deepEqual(
        groupItem.children.map((child) => child.id),
        [
          "group:view:team-elena",
          "group:message:team-elena",
          "group:manage:team-elena",
        ],
        "includes view, message, and manage actions on group item"
      );
      assert.strictEqual(
        groupItem.children.find(
          (child) => child.id === "group:manage:team-elena"
        ).url,
        "/g/team-elena/manage",
        "builds manage group URL"
      );

      await groupItem.children
        .find((child) => child.id === "group:message:team-elena")
        .perform();
      assert.true(
        pmSpy.calledTwice,
        "opens composer twice across user and group DM quick actions"
      );
      assert.true(
        pmSpy.secondCall.calledWithMatch({
          recipients: "team-elena",
          hasGroups: true,
        }),
        "forwards hasGroups: true to composer.open for group PMs"
      );

      const restrictedGroupItem = items.find(
        (item) => item.id === "group:elena-admins-only"
      );
      assert.false(
        restrictedGroupItem.children.some(
          (child) => child.id === "group:message:elena-admins-only"
        ),
        "omits group message action when group is not messageable"
      );
    } finally {
      resetTransformers();
    }

    resetUserSearchCache();
    updateCurrentUser({
      id: 42,
      username: "elena",
      admin: false,
      moderator: false,
      can_send_private_messages: false,
    });
    const singleActionItems = await getAsyncItems({
      query: "elena",
      context: buildContext(this.owner),
    });
    const selfUserItem = singleActionItems.find(
      (item) => item.id === "user:elena"
    );
    assert.strictEqual(
      selfUserItem.url,
      "/u/elena",
      "falls back to direct profile URL when only one user action applies"
    );
    assert.strictEqual(
      selfUserItem.children,
      undefined,
      "omits sub-menu when only one action applies"
    );

    const restrictedNonAdminGroup = singleActionItems.find(
      (item) => item.id === "group:elena-admins-only"
    );
    assert.strictEqual(
      restrictedNonAdminGroup.url,
      "/g/elena-admins-only",
      "falls back to direct group URL for non-admin when group is not messageable"
    );
    assert.strictEqual(
      restrictedNonAdminGroup.children,
      undefined,
      "omits sub-menu for restricted non-messageable group for non-admin"
    );
  });

  test("does not open command center via service when currentUser is absent", async function (assert) {
    const siteSettings = this.owner.lookup("service:site-settings");
    siteSettings.enable_command_center = true;

    this.owner.unregister("service:current-user");
    this.owner.register("service:current-user", null, { instantiate: false });

    const commandCenter = this.owner.lookup("service:command-center");
    const result = await commandCenter.open();

    assert.strictEqual(
      result,
      null,
      "returns null when currentUser is not logged in"
    );
    assert.false(
      commandCenter.isOpen,
      "keeps command center closed for anonymous users"
    );
  });

  test("jumps to highest_post_number on last-post command even when last post is rendered in DOM", async function (assert) {
    const topicController = this.owner.lookup("controller:topic");
    const sendStub = sinon.stub(topicController, "send");
    const marker = document.createElement("div");
    marker.id = "post_5";
    document.body.appendChild(marker);

    try {
      const context = {
        ...buildContext(this.owner),
        topic: { id: 12, highest_post_number: 5, details: {} },
      };
      const items = getSyncItems({ query: "last post", context });
      const lastPostItem = items.find((item) => item.id === "topic:last-post");

      assert.notStrictEqual(
        lastPostItem,
        undefined,
        "includes topic:last-post on topic routes"
      );

      await lastPostItem.perform();
      assert.true(
        sendStub.calledOnceWithExactly("jumpToPost", 5),
        "invokes jumpToPost with highest_post_number instead of jumpBottom"
      );
    } finally {
      marker.remove();
    }
  });

  test("derives effective mode from typed >, #, and @ prefixes across sync and async results", async function (assert) {
    resetUserSearchCache();
    resetCategoryTagSearchCache();
    const siteSettings = this.owner.lookup("service:site-settings");
    siteSettings.tagging_enabled = true;
    const site = this.owner.lookup("service:site");
    site.set("categories", [
      Category.create({ id: 1, name: "Support", slug: "support" }),
    ]);
    site.set("top_tags", ["monkey"]);

    pretender.get("/u/search/users", () =>
      response({
        users: [{ id: 77, username: "elena", name: "Elena Rossi" }],
        groups: [],
      })
    );
    pretender.get("/search/query", () =>
      response({
        posts: [],
        topics: [
          {
            id: 901,
            title: "Latest topic",
            fancy_title: "Latest topic",
            slug: "latest-topic",
          },
        ],
        users: [],
        groups: [],
      })
    );

    const context = buildContext(this.owner);

    const commandSync = getSyncItems({ query: "> latest", context });
    const commandAsync = await getAsyncItems({ query: "> latest", context });
    assert.false(
      commandSync.some((item) => item.id === "nav:latest"),
      "excludes navigation items when > command prefix is typed"
    );
    assert.false(
      commandAsync.some((item) => item.id === "search:all:latest"),
      "skips default search provider when > command prefix is typed"
    );

    const bareCommandSync = getSyncItems({ query: ">", context });
    assert.true(
      bareCommandSync.length > 0,
      "surfaces command items when bare > is typed"
    );
    assert.true(
      bareCommandSync.every(
        (item) => item.group === "actions" || item.group === "contextual"
      ),
      "restricts bare > results to command and contextual items"
    );

    const entitySync = getSyncItems({ query: "#support", context });
    const entityAsync = await getAsyncItems({ query: "#monkey", context });
    assert.false(
      entitySync.some(
        (item) => item.group === "navigation" || item.group === "actions"
      ),
      "excludes navigation and actions when # entity prefix is typed"
    );
    assert.true(
      entitySync.some((item) => item.id === "category:1"),
      "keeps categories when # entity prefix is typed"
    );
    assert.true(
      entityAsync.some((item) => item.id === "tag:monkey"),
      "keeps tags when # entity prefix is typed"
    );

    const userSync = getSyncItems({ query: "@elena", context });
    const userAsync = await getAsyncItems({ query: "@elena", context });
    assert.strictEqual(
      userSync.length,
      0,
      "excludes sync navigation/actions/admin when @ user prefix is typed"
    );
    assert.true(
      userAsync.some((item) => item.id === "user:elena"),
      "returns user matches when @ prefix is typed"
    );
  });

  test("preserves locked group and item order while appending new items below", function (assert) {
    const lockedLayout = {
      groupOrder: ["admin", "navigation"],
      itemOrderByGroup: new Map([
        [
          "admin",
          new Map([
            ["admin:first", 0],
            ["admin:second", 1],
          ]),
        ],
        ["navigation", new Map([["nav:shared", 0]])],
      ]),
    };

    const grouped = groupItems(
      [
        {
          id: "nav:shared",
          label: "Shared nav",
          url: "/shared-url",
          group: "navigation",
          score: 50,
          matchTier: MATCH_TIER.PARTIAL,
        },
        {
          id: "admin:first",
          label: "Admin one",
          url: "/admin/one",
          group: "admin",
          score: 10,
          matchTier: MATCH_TIER.PARTIAL,
        },
        {
          id: "admin:second",
          label: "Admin two",
          url: "/admin/two",
          group: "admin",
          score: 20,
          matchTier: MATCH_TIER.PARTIAL,
        },
        {
          id: "admin:late-high",
          label: "Admin late high",
          url: "/admin/late",
          group: "admin",
          score: 500,
          matchTier: MATCH_TIER.DIRECT,
        },
        {
          id: "user:elena",
          label: "elena",
          url: "/u/elena",
          group: "users",
          score: 1000,
          matchTier: MATCH_TIER.DIRECT,
        },
        {
          id: "plugin:shared",
          label: "Plugin duplicate",
          url: "/shared-url",
          group: "custom",
          prioritized: true,
          score: 900,
          matchTier: MATCH_TIER.DIRECT,
        },
      ],
      { isAdmin: true, lockedLayout }
    );

    assert.deepEqual(
      grouped.map((group) => group.key),
      ["admin", "navigation", "users"],
      "keeps locked group order ahead of higher-tier unlocked groups"
    );
    assert.deepEqual(
      grouped[0].items.map((item) => item.id),
      ["admin:first", "admin:second", "admin:late-high"],
      "keeps locked items in order ahead of late higher-scoring additions"
    );
    assert.deepEqual(
      grouped[1].items.map((item) => item.id),
      ["nav:shared"],
      "does not evict locked navigation items during URL deduplication"
    );
  });

  test("filters and re-highlights stale async items across query refinement", function (assert) {
    const context = buildContext(this.owner);
    const previous = [
      {
        id: "user:elena",
        label: "elena",
        group: "users",
        modes: ["default", "users"],
        url: "/u/elena",
      },
      {
        id: "tag:monkey",
        label: "monkey",
        group: "tags",
        modes: ["default", "entities"],
        url: "/tag/monkey",
      },
      {
        id: "search:all:ele",
        label: "Search all for ele",
        group: "search",
        modes: ["default"],
        url: "/search?q=ele",
      },
    ];

    const refined = filterStaleAsyncItems(previous, {
      query: "elen",
      context,
    });
    assert.deepEqual(
      refined.map((item) => item.id),
      ["user:elena"],
      "keeps matching user items and drops non-matching and search fallback items"
    );
    assert.deepEqual(
      refined[0].labelSegments,
      [
        { text: "elen", match: true },
        { text: "a", match: false },
      ],
      "recomputes highlight segments for the refined query"
    );

    const prefixed = filterStaleAsyncItems(previous, {
      query: "@elen",
      context,
    });
    assert.deepEqual(
      prefixed.map((item) => item.id),
      ["user:elena"],
      "honors @ prefix when filtering stale async items"
    );

    const empty = filterStaleAsyncItems(previous, {
      query: "   ",
      context,
    });
    assert.strictEqual(
      empty.length,
      0,
      "clears all stale async items when query becomes empty"
    );
  });

  test("serves preloaded admin catalog synchronously on subsequent sync evaluations", async function (assert) {
    updateCurrentUser({ id: 501, admin: true, moderator: false });
    pretender.get("/admin/search/all.json", () =>
      response(adminSearchFixtures["/admin/search/all.json"])
    );

    const context = buildContext(this.owner);
    const beforePreload = getSyncItems({ query: "title", context });
    assert.false(
      beforePreload.some((item) => item.id === "admin:setting:title"),
      "does not include uncached admin settings before preload finishes"
    );

    await preloadProviders(context);

    const afterPreload = getSyncItems({ query: "title", context });
    assert.true(
      afterPreload.some((item) => item.id === "admin:setting:title"),
      "includes admin settings synchronously once preloaded into sessionCache"
    );
  });

  test("builds category prefixes matching sidebar styles and custom overrides", function (assert) {
    const site = this.owner.lookup("service:site");
    const siteSettings = this.owner.lookup("service:site-settings");
    siteSettings.enable_emoji = true;

    site.set("categories", [
      {
        id: 10,
        name: "Engineering",
        slug: "engineering",
        style_type: "icon",
        icon: "shield-halved",
        color: "E45735",
        read_restricted: true,
      },
      {
        id: 11,
        name: "Site Feedback",
        slug: "site-feedback",
        style_type: "emoji",
        emoji: "thought_balloon",
        color: "808281",
        read_restricted: false,
      },
      {
        id: 12,
        name: "Staff",
        slug: "staff",
        style_type: "emoji",
        emoji: "shield",
        color: "E45735",
        read_restricted: true,
      },
      {
        id: 13,
        name: "Design",
        slug: "design",
        style_type: "square",
        color: "8B5CF6",
        read_restricted: false,
      },
      {
        id: 14,
        name: "Parent Color Source",
        slug: "parent-color-source",
        style_type: "square",
        color: "25AAE2",
        read_restricted: false,
      },
      {
        id: 15,
        name: "Sub Design",
        slug: "sub-design",
        style_type: "square",
        color: "8B5CF6",
        parent_category_id: 14,
        read_restricted: true,
      },
      {
        id: 16,
        name: "Missing Icon",
        slug: "missing-icon",
        style_type: "icon",
        icon: null,
        color: "0088CC",
        read_restricted: false,
      },
      {
        id: 17,
        name: "Missing Emoji",
        slug: "missing-emoji",
        style_type: "emoji",
        emoji: null,
        color: "3AB54A",
        read_restricted: false,
      },
    ]);

    const items = getSyncItems({
      query: "#",
      context: buildContext(this.owner),
    });

    const iconCategory = items.find((item) => item.id === "category:10");
    assert.strictEqual(iconCategory.prefixType, "icon");
    assert.strictEqual(iconCategory.prefixValue, "shield-halved");
    assert.strictEqual(iconCategory.prefixColor, "#E45735");
    assert.strictEqual(iconCategory.prefixBadge, "category.restricted");

    const feedbackCategory = items.find((item) => item.id === "category:11");
    assert.strictEqual(feedbackCategory.prefixType, "emoji");
    assert.strictEqual(feedbackCategory.prefixValue, "thought_balloon");
    assert.strictEqual(feedbackCategory.prefixColor, undefined);
    assert.strictEqual(feedbackCategory.prefixBadge, undefined);

    const staffCategory = items.find((item) => item.id === "category:12");
    assert.strictEqual(staffCategory.prefixType, "emoji");
    assert.strictEqual(staffCategory.prefixValue, "shield");
    assert.strictEqual(staffCategory.prefixColor, undefined);
    assert.strictEqual(staffCategory.prefixBadge, "category.restricted");

    const designCategory = items.find((item) => item.id === "category:13");
    assert.strictEqual(designCategory.prefixType, "square");
    assert.deepEqual(designCategory.prefixValue, ["#8B5CF6"]);
    assert.strictEqual(designCategory.color, "8B5CF6");

    const subDesignCategory = items.find((item) => item.id === "category:15");
    assert.strictEqual(subDesignCategory.prefixType, "square");
    assert.deepEqual(subDesignCategory.prefixValue, ["#25AAE2", "#8B5CF6"]);
    assert.strictEqual(subDesignCategory.prefixBadge, "category.restricted");

    const missingIcon = items.find((item) => item.id === "category:16");
    assert.strictEqual(missingIcon.prefixType, "square");
    assert.deepEqual(missingIcon.prefixValue, ["#0088CC"]);

    const missingEmoji = items.find((item) => item.id === "category:17");
    assert.strictEqual(missingEmoji.prefixType, "square");
    assert.deepEqual(missingEmoji.prefixValue, ["#3AB54A"]);

    siteSettings.enable_emoji = false;
    const emojiDisabledItems = getSyncItems({
      query: "#",
      context: buildContext(this.owner),
    });
    const disabledFeedback = emojiDisabledItems.find(
      (item) => item.id === "category:11"
    );
    assert.strictEqual(
      disabledFeedback.prefixType,
      "square",
      "falls back to square when enable_emoji is false"
    );
    assert.deepEqual(disabledFeedback.prefixValue, ["#808281"]);

    siteSettings.enable_emoji = true;

    try {
      registerCustomCategoryLockIcon("shield");
      registerCustomCategorySectionLinkPrefix({
        categoryId: 13,
        prefixType: "span",
        prefixValue: ["112233", "445566"],
      });
      registerCustomCategorySectionLinkPrefix({
        categoryId: 11,
        prefixType: "icon",
        prefixValue: "wrench",
        prefixColor: "ABCDEF",
      });

      const customItems = getSyncItems({
        query: "#",
        context: buildContext(this.owner),
      });

      const customSpanCategory = customItems.find(
        (item) => item.id === "category:13"
      );
      assert.strictEqual(customSpanCategory.prefixType, "square");
      assert.deepEqual(customSpanCategory.prefixValue, ["#112233", "#445566"]);

      const customIconCategory = customItems.find(
        (item) => item.id === "category:11"
      );
      assert.strictEqual(customIconCategory.prefixType, "icon");
      assert.strictEqual(customIconCategory.prefixValue, "wrench");
      assert.strictEqual(customIconCategory.prefixColor, "#ABCDEF");

      const customLockCategory = customItems.find(
        (item) => item.id === "category:12"
      );
      assert.strictEqual(customLockCategory.prefixBadge, "shield");
    } finally {
      resetCustomCategorySectionLinkPrefix();
      resetCustomCategoryLockIcon();
    }
  });

  test("sanitizes square prefix fields on registered providers", function (assert) {
    registerCommandCenterProvider({
      id: "square-prefix-sanitizer",
      modes: ["default"],
      getItems() {
        return [
          {
            id: "square:valid",
            label: "Square Valid",
            url: "/square-valid",
            group: "plugin-prefix",
            prefixType: "square",
            prefixValue: ["0088cc", "not-a-color", "#ff0000", "123456"],
            prefixBadge: "lock",
          },
          {
            id: "square:invalid",
            label: "Square Invalid",
            url: "/square-invalid",
            group: "plugin-prefix",
            prefixType: "square",
            prefixValue: ["rgb(1, 2, 3)", "expression(1)", "#12"],
            prefixBadge: "lock",
          },
        ];
      },
    });

    const items = getSyncItems({
      query: "square",
      context: buildContext(this.owner),
    });

    const valid = items.find((item) => item.id === "square:valid");
    assert.strictEqual(valid.prefixType, "square");
    assert.deepEqual(valid.prefixValue, ["#0088cc", "#ff0000"]);
    assert.strictEqual(valid.prefixBadge, "lock");

    const invalid = items.find((item) => item.id === "square:invalid");
    assert.strictEqual(invalid.prefixType, undefined);
    assert.strictEqual(invalid.prefixValue, undefined);
    assert.strictEqual(invalid.prefixBadge, undefined);
  });

  test("caps tag search limit at max_tag_search_results and omits limit when unset", async function (assert) {
    const siteSettings = this.owner.lookup("service:site-settings");
    siteSettings.tagging_enabled = true;

    const recordedLimits = [];
    pretender.get("/tags/filter/search", (request) => {
      const requestedLimit = request.queryParams.limit;
      if (
        requestedLimit !== undefined &&
        Number(requestedLimit) > siteSettings.max_tag_search_results
      ) {
        return response(400, { errors: ["limit is invalid"] });
      }

      recordedLimits.push(requestedLimit);
      return response({
        results: [{ id: 90, name: "alpha-tag", slug: "alpha-tag" }],
      });
    });

    siteSettings.max_tag_search_results = 5;
    let items = await getAsyncItems({
      query: "#alpha",
      context: buildContext(this.owner),
    });
    assert.strictEqual(
      recordedLimits.at(-1),
      "5",
      "uses max_tag_search_results when lower than the 6-item cap"
    );
    assert.true(
      items.some((item) => item.id === "tag:alpha-tag"),
      "returns matched tag at default max_tag_search_results = 5"
    );

    siteSettings.max_tag_search_results = 3;
    items = await getAsyncItems({
      query: "#alpha",
      context: buildContext(this.owner),
    });
    assert.strictEqual(
      recordedLimits.at(-1),
      "3",
      "respects lower max_tag_search_results settings"
    );
    assert.true(
      items.some((item) => item.id === "tag:alpha-tag"),
      "returns matched tag when limit = 3"
    );

    siteSettings.max_tag_search_results = 20;
    items = await getAsyncItems({
      query: "#alpha",
      context: buildContext(this.owner),
    });
    assert.strictEqual(
      recordedLimits.at(-1),
      "6",
      "caps request limit at 6 when max_tag_search_results is higher"
    );
    assert.true(
      items.some((item) => item.id === "tag:alpha-tag"),
      "returns matched tag when capped at 6"
    );

    siteSettings.max_tag_search_results = undefined;
    items = await getAsyncItems({
      query: "#alpha",
      context: buildContext(this.owner),
    });
    assert.strictEqual(
      recordedLimits.at(-1),
      undefined,
      "omits limit parameter when max_tag_search_results is unset"
    );
    assert.true(
      items.some((item) => item.id === "tag:alpha-tag"),
      "returns matched tag when limit is omitted"
    );
  });

  test("uses discovery.topicCreator and default_subcategory_on_read_only_category for topic creation", async function (assert) {
    const store = this.owner.lookup("service:store");
    const site = this.owner.lookup("service:site");
    const siteSettings = this.owner.lookup("service:site-settings");
    siteSettings.default_subcategory_on_read_only_category = true;

    const readOnlyParent = store.createRecord("category", {
      id: 20,
      name: "Parent",
      slug: "parent",
      permission: 2,
    });
    const writableSub = store.createRecord("category", {
      id: 21,
      name: "General Sub",
      slug: "general-sub",
      permission: 1,
      parent_category_id: 20,
    });
    site.set("categories", [readOnlyParent, writableSub]);

    const context = buildContext(this.owner);
    const openNewTopicStub = sinon.spy();
    const topicCreatorCreateSpy = sinon.spy();

    const activeCreatorItems = getSyncItems({
      query: "new topic",
      context: {
        ...context,
        composer: { openNewTopic: openNewTopicStub },
        category: readOnlyParent,
        tag: { name: "release" },
        discovery: {
          ...context.discovery,
          topicCreator: {
            canCreate: () => true,
            create: topicCreatorCreateSpy,
          },
        },
      },
    });

    const contextualNewTopic = activeCreatorItems.find(
      (item) => item.id === "category:new-topic:21"
    );
    const globalCreateTopic = activeCreatorItems.find(
      (item) => item.id === "action:create-topic"
    );

    assert.notStrictEqual(
      contextualNewTopic,
      undefined,
      "surfaces contextual New topic action targeting writable subcategory on read-only parent"
    );
    assert.notStrictEqual(
      globalCreateTopic,
      undefined,
      "surfaces global create topic action"
    );

    await contextualNewTopic.perform();
    await globalCreateTopic.perform();

    assert.strictEqual(
      topicCreatorCreateSpy.callCount,
      2,
      "delegates both topic creation actions to discovery.topicCreator.create"
    );
    assert.true(
      openNewTopicStub.notCalled,
      "does not bypass discovery.topicCreator by calling composer.openNewTopic directly"
    );

    const disabledCreatorItems = getSyncItems({
      query: "new topic",
      context: {
        ...context,
        composer: { openNewTopic: openNewTopicStub },
        category: readOnlyParent,
        discovery: {
          ...context.discovery,
          topicCreator: {
            canCreate: () => false,
            create: topicCreatorCreateSpy,
          },
        },
      },
    });
    assert.false(
      disabledCreatorItems.some(
        (item) =>
          item.id === "category:new-topic:21" ||
          item.id === "action:create-topic"
      ),
      "respects discovery.topicCreator.canCreate returning false"
    );

    const fallbackItems = getSyncItems({
      query: "new topic",
      context: {
        ...context,
        composer: { openNewTopic: openNewTopicStub },
        category: readOnlyParent,
        tag: { name: "release" },
        discovery: {
          ...context.discovery,
          topicCreator: null,
        },
      },
    });

    const fallbackContextual = fallbackItems.find(
      (item) => item.id === "category:new-topic:21"
    );
    const fallbackGlobal = fallbackItems.find(
      (item) => item.id === "action:create-topic"
    );

    assert.notStrictEqual(
      fallbackContextual,
      undefined,
      "resolves writable subcategory in fallback path too"
    );
    await fallbackContextual.perform();
    assert.true(
      openNewTopicStub.calledOnceWithExactly({
        category: writableSub,
        tags: "release",
      }),
      "passes resolved subcategory and active tag when discovery.topicCreator is absent"
    );

    await fallbackGlobal.perform();
    assert.true(
      openNewTopicStub.secondCall.calledWithExactly({
        category: writableSub,
        tags: "release",
      }),
      "global create action also preserves resolved subcategory and active tag without topicCreator"
    );
  });
});
