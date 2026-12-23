import { waitUntil } from "@ember/test-helpers";
import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import sinon from "sinon";
import { resetCategoryTagSearchCache } from "discourse/lib/category-tag-search";
import {
  registerCommandCenterAction,
  registerCommandCenterProvider,
  registerCommandCenterUserLink,
} from "discourse/lib/command-center/registry";
import { clearPopupMenuOptions } from "discourse/lib/composer/custom-popup-menu-options";
import { restoreBaseUri, setPrefix } from "discourse/lib/get-url";
import { withPluginApi } from "discourse/lib/plugin-api";
import {
  registerCustomCategoryLockIcon,
  registerCustomCategorySectionLinkPrefix,
  resetCustomCategoryLockIcon,
  resetCustomCategorySectionLinkPrefix,
} from "discourse/lib/sidebar/user/categories-section/category-section-link";
import { resetTransformers } from "discourse/lib/transformer";
import DiscourseURL from "discourse/lib/url";
import { resetUserSearchCache } from "discourse/lib/user-search";
import Category from "discourse/models/category";
import { addNavItem, clearNavItems } from "discourse/models/nav-item";
import Topic from "discourse/models/topic";
import {
  buildContext,
  executeItem,
  filterStaleAsyncItems,
  getAsyncItems,
  getRecentItems,
  getSubMenuItems,
  getSyncItems,
  groupItems,
  recordSelection,
  sanitizeItem,
} from "discourse/static/command-center/engine";
import { MATCH_TIER } from "discourse/static/command-center/fuzzy-match";
import {
  buildTagUrl,
  sanitizeCommandUrl,
  sanitizeHexColor,
  sanitizeImageUrl,
} from "discourse/static/command-center/url-utils";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import {
  logIn,
  updateCurrentUser,
} from "discourse/tests/helpers/qunit-helpers";
import I18n, { i18n } from "discourse-i18n";

function makeItem(id, label, group, extra = {}) {
  return { id, label, group, ...extra };
}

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
      if (route === "userPrivateMessages.tags.show") {
        const username = (models[0]?.username || models[0] || "").toLowerCase();
        return `/u/${username}/messages/tags/${encodeURIComponent(models[1])}`;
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

  test("lazily loads runtime bundle and allows anonymous open unless login_required is enabled", async function (assert) {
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

    const siteSettings = this.owner.lookup("service:site-settings");
    siteSettings.enable_command_center = true;

    this.owner.unregister("service:current-user");
    this.owner.register("service:current-user", null, { instantiate: false });

    siteSettings.login_required = true;
    const blockedResult = await commandCenter.open();
    assert.strictEqual(
      blockedResult,
      null,
      "returns null when anonymous on a login_required site"
    );
    assert.false(
      commandCenter.isOpen,
      "keeps command center closed for anonymous users when login_required is true"
    );

    siteSettings.login_required = false;
    const openPromise = commandCenter.open();
    await waitUntil(() => commandCenter.isOpen);
    assert.true(
      commandCenter.isOpen,
      "opens command center for anonymous users when login_required is false"
    );
    await commandCenter.close();
    await openPromise;
    assert.false(
      commandCenter.isOpen,
      "closes command center cleanly for anonymous users"
    );
  });

  test("autodiscovers core routes, nav menu items, categories, tags, user nav, and actions", function (assert) {
    const siteSettings = this.owner.lookup("service:site-settings");
    siteSettings.tagging_enabled = true;
    siteSettings.top_menu = "latest|new|unread|hot|top|bookmarks|categories";

    const site = this.owner.lookup("service:site");
    site.set("categories", [
      { id: 1, name: "Support", slug: "support", color: "0088CC" },
    ]);
    site.set("top_tags", ["monkey"]);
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
    for (const [query, id] of [
      ["new", "nav:new"],
      ["unread", "nav:unread"],
      ["hot", "nav:hot"],
      ["bookmarks", "nav:bookmarks"],
      ["categories", "nav:categories"],
      ["monkey", "tag:monkey"],
      ["keyboard shortcuts", "action:keyboard-shortcuts"],
      ["log out", "action:logout"],
    ]) {
      assert.true(
        matchesFor(query).some((item) => item.id === id),
        `discovers ${id} for query "${query}"`
      );
    }
    assert.true(
      matchesFor("custom tab").some(
        (item) =>
          item.id === "nav:extra:custom-nav" && item.url === "/custom-tab"
      ),
      "includes extra registered nav bar items"
    );
    assert.true(
      getSyncItems({ query: "", context })
        .filter((item) => item.group === "navigation")
        .every((item) => item.subtitle === undefined),
      "omits subtitles from navigation items"
    );
    assert.strictEqual(
      matchesFor("custom tab").find(
        (item) => item.id === "nav:extra:custom-nav"
      )?.subtitle,
      undefined,
      "omits subtitle from extra nav bar items"
    );
    assert.strictEqual(
      matchesFor("everything").find((item) => item.id === "sidebar:Everything")
        ?.subtitle,
      undefined,
      "omits subtitle from sidebar navigation items"
    );
    assert.true(
      matchesFor("support").some(
        (item) => item.id === "category:1" && item.color === "0088CC"
      ),
      "discovers categories directly in main flow"
    );
    assert.true(
      matchesFor("interface").some((item) =>
        item.url?.includes("/preferences/interface")
      ),
      "discovers user preferences navigation links"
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

  test("only offers plugin user shortcuts visible to the current user", function (assert) {
    withPluginApi((api) => {
      api.registerCommandCenterUserLink("activity", {
        name: "custom-activity",
        route: "userActivity.custom",
        label: "user.activity_stream",
        displayed: ({ currentUser }) => currentUser.staff,
      });
    });

    const shortcut = () =>
      getSyncItems({ query: "custom activity", owner: this.owner }).find(
        (item) => item.id === "user-nav:activity:custom-activity"
      );

    updateCurrentUser({ admin: true });
    assert.strictEqual(
      shortcut()?.url,
      "/userActivity/custom",
      "staff can open the registered route"
    );

    updateCurrentUser({ admin: false, moderator: false });
    assert.strictEqual(
      shortcut(),
      undefined,
      "the shortcut is hidden from other members"
    );
  });

  test("a failing plugin user shortcut leaves other navigation available", function (assert) {
    registerCommandCenterUserLink("activity", {
      name: "broken-activity",
      route: "userActivity.broken",
      label: "user.activity_stream",
      displayed() {
        throw new Error("Missing plugin state");
      },
    });

    const items = getSyncItems({ query: "interface", owner: this.owner });
    assert.true(
      items.some((item) => item.url?.includes("/preferences/interface")),
      "preferences still appear after the broken shortcut"
    );
  });

  test("supports external providers and actions, deduplicates nav URLs, and isolates errors", async function (assert) {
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

    const context = buildContext(this.owner);
    const pluginItems = getSyncItems({ query: "plugin", context });
    assert.true(
      pluginItems.some((item) => item.id === "plugin:route-1"),
      "includes items from external provider"
    );
    assert.true(
      pluginItems.some((item) => item.id === "plugin:custom-action"),
      "includes external registered actions"
    );

    const healthySync = getSyncItems({ query: "healthy sync", context });
    assert.true(
      healthySync.some((item) => item.id === "healthy:action"),
      "keeps healthy external actions when a sibling condition throws"
    );

    const asyncResults = await getAsyncItems({ query: "healthy", context });
    assert.true(
      asyncResults.some((item) => item.id === "healthy:async-item"),
      "keeps healthy async provider results when another throws synchronously"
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

  test("records recents per identity, routes via DiscourseURL, and drops unauthorized metadata", async function (assert) {
    const routeStub = sinon.stub(DiscourseURL, "routeTo");
    const keyValueStore = this.owner.lookup("service:key-value-store");
    const site = this.owner.lookup("service:site");
    site.set("categories", [
      { id: 42, name: "Secret Crew", slug: "secret-crew", color: "AA0000" },
    ]);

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
    assert.strictEqual(
      getRecentItems(
        keyValueStore,
        this.owner.lookup("service:current-user")
      )[0]?.id,
      "nav:categories",
      "records navigated item in recent items"
    );
    assert.true(
      getSyncItems({ query: "", context: buildContext(this.owner) }).some(
        (item) => item.group === "recent" && item.id === "nav:categories"
      ),
      "surfaces recent items when query is empty"
    );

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

  test("orders groups by default, admin-route, and prioritized rules", function (assert) {
    const standardItems = [
      makeItem("action:a", "Action A", "actions", { url: "/a" }),
      makeItem("nav:a", "Nav A", "navigation", { url: "/n" }),
      makeItem("user:a", "Account A", "user", { url: "/u" }),
      makeItem("cat:a", "Cat A", "categories", { url: "/c/a" }),
      makeItem("tag:a", "Tag A", "tags", { url: "/tag/a" }),
      makeItem("plugin:a", "Plugin A", "plugin-custom", {
        url: "/p",
        groupLabel: "Plugin",
      }),
      makeItem("admin:a", "Admin A", "admin", { url: "/admin/a" }),
      makeItem("report:a", "Report A", "reports", { url: "/admin/reports/a" }),
      makeItem("setting:a", "Setting A", "admin_settings", {
        url: "/admin/config/a?filter=x",
      }),
    ];

    assert.deepEqual(
      groupItems(standardItems).map((group) => group.key),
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
      groupItems(standardItems, { isAdmin: true }).map((group) => group.key),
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

    const prioritizedItems = [
      makeItem("ctx:a", "Context A", "contextual", { url: "/t/1" }),
      makeItem("recent:a", "Recent A", "recent", { url: "/recent" }),
      makeItem("action:a", "Action A", "actions", { url: "/a" }),
      makeItem("nav:a", "Nav A", "navigation", { url: "/n" }),
      makeItem("admin:a", "Admin A", "admin", { url: "/admin/a" }),
      makeItem("plugin:regular", "Regular Plugin", "plugin-regular", {
        url: "/p",
        groupLabel: "Regular Plugin",
      }),
      makeItem("focus:action", "Focus Action", "plugin-focus", {
        groupLabel: "Focused",
      }),
      makeItem("focus:item", "Focus Item", "plugin-focus", {
        url: "/focus/1",
        groupLabel: "Focused",
        prioritized: true,
      }),
    ];

    const groupedDefault = groupItems(prioritizedItems);
    assert.deepEqual(
      groupedDefault.map((group) => group.key),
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
      groupedDefault[0].items.map((item) => item.id),
      ["focus:item", "focus:action"],
      "places prioritized items ahead of non-prioritized items within the same group"
    );
    assert.deepEqual(
      groupItems(prioritizedItems, { isAdmin: true }).map((group) => group.key),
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

  test("caps prioritized groups on empty queries, omits recent duplicates, and boosts search scores", async function (assert) {
    sinon.stub(DiscourseURL, "routeTo");

    registerCommandCenterProvider({
      id: "focus-items-provider",
      modes: ["default"],
      getItems() {
        return [
          makeItem("focus:action", "Focus Action", "plugin-focus", {
            url: "/focus/action",
            groupLabel: "Focused",
          }),
          ...Array.from({ length: 7 }, (_, index) =>
            makeItem(
              `focus:item-${index + 1}`,
              `Focus Item ${index + 1}`,
              "plugin-focus",
              {
                url: `/focus/${index + 1}`,
                groupLabel: "Focused",
                prioritized: true,
              }
            )
          ),
        ];
      },
    });
    registerCommandCenterProvider({
      id: "boost-sync-provider",
      modes: ["default"],
      getItems: () => [
        makeItem("sync:normal", "Alpha Entry", "plugin-alpha", {
          url: "/alpha-normal",
          groupLabel: "Alpha",
        }),
        makeItem("sync:prioritized", "Alpha Entry", "plugin-alpha", {
          url: "/alpha-prioritized",
          groupLabel: "Alpha",
          prioritized: true,
        }),
      ],
    });
    registerCommandCenterProvider({
      id: "boost-async-provider",
      async: true,
      modes: ["default"],
      getItems: async () => [
        makeItem("async:normal", "Beta Entry", "plugin-beta", {
          url: "/beta-normal",
          groupLabel: "Beta",
        }),
        makeItem("async:prioritized", "Beta Entry", "plugin-beta", {
          url: "/beta-prioritized",
          groupLabel: "Beta",
          prioritized: true,
        }),
      ],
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

    const context = buildContext(this.owner);
    const emptyResults = getSyncItems({ query: "", context });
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
    assert.strictEqual(
      groupItems(emptyResults)[0]?.key,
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

    const syncResults = getSyncItems({ query: "alpha", context });
    assert.strictEqual(
      syncResults.find((item) => item.id === "sync:prioritized").score -
        syncResults.find((item) => item.id === "sync:normal").score,
      20,
      "adds +20 score boost for prioritized sync items"
    );

    const asyncResults = await getAsyncItems({ query: "beta", context });
    assert.strictEqual(
      asyncResults.find((item) => item.id === "async:prioritized").score -
        asyncResults.find((item) => item.id === "async:normal").score,
      20,
      "adds +20 score boost for prioritized async items"
    );
  });

  test("rejects unsafe URL schemes across providers, recents, and execution", async function (assert) {
    const scriptUrl = ["javascript", "alert(1)"].join(":");

    for (const [input, expected, label] of [
      [scriptUrl, null, "rejects script URLs"],
      ["data:text/html,<script>", null, "rejects data: URLs"],
      ["//evil.example/path", null, "rejects protocol-relative URLs"],
      ["/\\evil.example/path", null, "rejects backslash-prefixed paths"],
      ["https://example.com/path", "https://example.com/path", "allows https"],
      ["/latest", "/latest", "allows site-relative paths"],
    ]) {
      assert.strictEqual(sanitizeCommandUrl(input), expected, label);
    }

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

  test("builds canonical tag URLs and honors active category and subfolder prefixes", function (assert) {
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
    registerCommandCenterUserLink("preferences", {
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

      assert.false(
        getSyncItems({ query: "votes", context: baseContext }).some(
          (item) => item.id === "nav:extra:votes"
        ),
        "omits category-specific extra nav items outside that category"
      );
      assert.strictEqual(
        getSyncItems({
          query: "votes",
          context: { ...baseContext, category: supportCategory },
        }).find((item) => item.id === "nav:extra:votes")?.url,
        "/forum/c/support/5/l/votes",
        "includes active category extra nav item with subfolder prefix"
      );
      assert.strictEqual(
        getSyncItems({
          query: "Custom Pref",
          context: buildContext(this.owner),
        }).find((item) => item.label.includes("Custom Pref"))?.url,
        "/forum/my/preferences/custom",
        "prefixes user-nav href links with subfolder base URI"
      );
    } finally {
      setPrefix("");
      restoreBaseUri();
    }
  });

  test("enforces topic creation, subcategory fallback, and contextual PM permissions", async function (assert) {
    updateCurrentUser({
      id: 19,
      can_create_topic: true,
      can_send_private_messages: true,
    });

    const store = this.owner.lookup("service:store");
    const site = this.owner.lookup("service:site");
    const siteSettings = this.owner.lookup("service:site-settings");
    siteSettings.default_subcategory_on_read_only_category = false;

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

    const baseContext = buildContext(this.owner);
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

    const openNewTopicStub = sinon.spy();
    const topicCreatorCreateSpy = sinon.spy();
    const baseCreatorContext = buildContext(this.owner);
    const creatorContextFor = (topicCreator) => ({
      ...baseCreatorContext,
      composer: { openNewTopic: openNewTopicStub },
      category: readOnlyParent,
      tag: { name: "release" },
      discovery: { ...baseCreatorContext.discovery, topicCreator },
    });

    const activeCreatorItems = getSyncItems({
      query: "new topic",
      context: creatorContextFor({
        canCreate: () => true,
        create: topicCreatorCreateSpy,
      }),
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
      "surfaces contextual New topic targeting writable subcategory on read-only parent"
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
      context: creatorContextFor({
        canCreate: () => false,
        create: topicCreatorCreateSpy,
      }),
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
      context: creatorContextFor(null),
    });
    await fallbackItems
      .find((item) => item.id === "category:new-topic:21")
      .perform();
    assert.true(
      openNewTopicStub.calledOnceWithExactly({
        category: writableSub,
        tags: "release",
      }),
      "passes resolved subcategory and active tag when discovery.topicCreator is absent"
    );
    await fallbackItems
      .find((item) => item.id === "action:create-topic")
      .perform();
    assert.true(
      openNewTopicStub.secondCall.calledWithExactly({
        category: writableSub,
        tags: "release",
      }),
      "global create action preserves resolved subcategory and active tag without topicCreator"
    );
  });

  test("sanitizes item prefix fields including hex colors, square swatches, and image URLs", function (assert) {
    const scriptUrl = ["javascript", "alert(1)"].join(":");

    for (const [fn, input, expected, label] of [
      [sanitizeHexColor, "0088cc", "#0088cc", "normalizes 6-digit hex color"],
      [sanitizeHexColor, " #fff ", "#fff", "normalizes 3-digit hex color"],
      [sanitizeHexColor, "red", null, "rejects non-hex color names"],
      [
        sanitizeImageUrl,
        "/uploads/avatar.png",
        "/uploads/avatar.png",
        "relative image",
      ],
      [
        sanitizeImageUrl,
        "https://cdn.example.com/a.png",
        "https://cdn.example.com/a.png",
        "https image",
      ],
      [
        sanitizeImageUrl,
        "//cdn.example.com/a.png",
        "//cdn.example.com/a.png",
        "protocol-relative CDN image",
      ],
      [sanitizeImageUrl, scriptUrl, null, "rejects script image URLs"],
      [
        sanitizeImageUrl,
        "data:image/svg+xml,<svg>",
        null,
        "rejects data image URLs",
      ],
    ]) {
      assert.strictEqual(fn(input), expected, label);
    }

    registerCommandCenterProvider({
      id: "prefix-sanitization",
      modes: ["default"],
      getItems: () => [
        makeItem("prefix:valid-icon", "Prefix Valid Icon", "plugin-prefix", {
          url: "/valid-icon",
          prefixType: "icon",
          prefixValue: "comments",
          prefixColor: "0088cc",
          prefixBadge: "lock",
          prefixActive: true,
        }),
        makeItem("prefix:bad-color", "Prefix Bad Color", "plugin-prefix", {
          url: "/bad-color",
          prefixType: "icon",
          prefixValue: "comments",
          prefixColor: "rgb(1, 2, 3)",
        }),
        makeItem("prefix:valid-image", "Prefix Valid Image", "plugin-prefix", {
          url: "/valid-image",
          prefixType: "image",
          prefixValue: "//cdn.example.com/avatar.png",
          prefixActive: true,
        }),
        makeItem(
          "prefix:unsafe-image",
          "Prefix Unsafe Image",
          "plugin-prefix",
          {
            url: "/unsafe-image",
            icon: "user",
            prefixType: "image",
            prefixValue: "data:text/html,<script>",
            prefixBadge: "lock",
            prefixActive: true,
          }
        ),
        makeItem(
          "prefix:unknown-type",
          "Prefix Unknown Type",
          "plugin-prefix",
          {
            url: "/unknown-type",
            prefixType: "script",
            prefixValue: "evil",
            prefixColor: "0088cc",
          }
        ),
        makeItem(
          "prefix:square-valid",
          "Prefix Square Valid",
          "plugin-prefix",
          {
            url: "/square-valid",
            prefixType: "square",
            prefixValue: ["0088cc", "not-a-color", "#ff0000", "123456"],
            prefixBadge: "lock",
          }
        ),
        makeItem(
          "prefix:square-invalid",
          "Prefix Square Invalid",
          "plugin-prefix",
          {
            url: "/square-invalid",
            prefixType: "square",
            prefixValue: ["rgb(1, 2, 3)", "expression(1)", "#12"],
            prefixBadge: "lock",
          }
        ),
      ],
    });

    const items = getSyncItems({
      query: "prefix",
      context: buildContext(this.owner),
    });
    const byId = Object.fromEntries(items.map((item) => [item.id, item]));

    assert.strictEqual(byId["prefix:valid-icon"].prefixColor, "#0088cc");
    assert.strictEqual(byId["prefix:valid-icon"].prefixBadge, "lock");
    assert.strictEqual(
      byId["prefix:valid-icon"].prefixActive,
      undefined,
      "ignores prefixActive on non-image prefix items"
    );
    assert.strictEqual(byId["prefix:bad-color"].prefixColor, undefined);
    assert.strictEqual(
      byId["prefix:valid-image"].prefixValue,
      "//cdn.example.com/avatar.png"
    );
    assert.true(byId["prefix:valid-image"].prefixActive);

    assert.strictEqual(byId["prefix:unsafe-image"].prefixType, undefined);
    assert.strictEqual(byId["prefix:unsafe-image"].prefixValue, undefined);
    assert.strictEqual(byId["prefix:unsafe-image"].icon, "user");

    assert.strictEqual(byId["prefix:unknown-type"].prefixType, undefined);
    assert.strictEqual(byId["prefix:unknown-type"].prefixColor, undefined);

    assert.strictEqual(byId["prefix:square-valid"].prefixType, "square");
    assert.deepEqual(byId["prefix:square-valid"].prefixValue, [
      "#0088cc",
      "#ff0000",
    ]);
    assert.strictEqual(byId["prefix:square-valid"].prefixBadge, "lock");

    assert.strictEqual(byId["prefix:square-invalid"].prefixType, undefined);
    assert.strictEqual(byId["prefix:square-invalid"].prefixValue, undefined);
    assert.strictEqual(byId["prefix:square-invalid"].prefixBadge, undefined);
  });

  test("pins primaryNav items, deduplicates Admin by route context, and boosts primaryNav search scores", function (assert) {
    const siteSettings = this.owner.lookup("service:site-settings");
    siteSettings.top_menu = "latest|new|unread|hot|top|categories";
    this.owner
      .lookup("service:site")
      .set("top_menu_items", [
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
    const staffKeys = staffGroups.map((group) => group.key);
    assert.true(
      staffKeys.indexOf("navigation") < staffKeys.indexOf("actions"),
      "places navigation ahead of actions on empty queries"
    );
    const staffNavGroup = staffGroups.find(
      (group) => group.key === "navigation"
    );
    assert.deepEqual(
      staffNavGroup.items.slice(0, 5).map((item) => item.id),
      ["nav:home", "nav:admin", "nav:latest", "nav:new", "nav:categories"],
      "pins Home, Admin, Latest, New, and Categories first for staff"
    );
    const adminNavItem = staffNavGroup.items.find(
      (item) => item.id === "nav:admin"
    );
    assert.strictEqual(adminNavItem.label, "Admin");
    assert.strictEqual(adminNavItem.subtitle, undefined);

    updateCurrentUser({ id: 411, admin: false, moderator: false });
    const userItems = getSyncItems({
      query: "",
      context: buildContext(this.owner),
    });
    assert.false(
      userItems.some((item) => item.id === "nav:admin"),
      "omits Admin navigation item for non-staff users"
    );
    assert.deepEqual(
      groupItems(userItems)
        .find((group) => group.key === "navigation")
        .items.slice(0, 4)
        .map((item) => item.id),
      ["nav:home", "nav:latest", "nav:new", "nav:categories"],
      "pins Home, Latest, New, and Categories first for non-staff users"
    );

    const adminSharedUrlItems = [
      makeItem("nav:admin", "Admin", "navigation", {
        url: "/admin",
        primaryNav: true,
      }),
      makeItem("admin:page:admin_home", "Dashboard", "admin", {
        url: "/admin",
      }),
    ];
    const forumGroups = groupItems(adminSharedUrlItems, { isAdmin: false });
    assert.true(
      forumGroups
        .find((group) => group.key === "navigation")
        .items.some((item) => item.id === "nav:admin"),
      "keeps primaryNav Admin item inside navigation outside admin routes"
    );
    assert.strictEqual(
      forumGroups.find((group) => group.key === "admin"),
      undefined,
      "deduplicates duplicate /admin dashboard entry outside admin routes"
    );

    const adminRouteGroups = groupItems(adminSharedUrlItems, { isAdmin: true });
    assert.true(
      adminRouteGroups
        .find((group) => group.key === "admin")
        .items.some((item) => item.id === "admin:page:admin_home"),
      "keeps admin dashboard inside admin group on admin routes"
    );
    assert.strictEqual(
      adminRouteGroups.find((group) => group.key === "navigation"),
      undefined,
      "deduplicates nav:admin in favor of admin dashboard on admin routes"
    );

    registerCommandCenterProvider({
      id: "primary-nav-score-test",
      modes: ["default"],
      getItems: (query) =>
        query.includes("primaryboost")
          ? [
              makeItem(
                "nav:primaryboost-secondary",
                "Primaryboost Entry",
                "navigation",
                { url: "/primaryboost-secondary" }
              ),
              makeItem("admin:primaryboost", "Primaryboost Entry", "admin", {
                url: "/admin/primaryboost",
              }),
              makeItem(
                "nav:primaryboost-primary",
                "Primaryboost Entry",
                "navigation",
                { url: "/primaryboost-primary", primaryNav: true }
              ),
              makeItem("ctx:primaryboost", "Primaryboost Entry", "contextual", {
                url: "/primaryboost-contextual",
              }),
            ]
          : [],
    });

    const context = buildContext(this.owner);
    const boostResults = getSyncItems({
      query: "primaryboost",
      context: { ...context, isAdmin: true },
    });
    const secondaryScore = boostResults.find(
      (item) => item.id === "nav:primaryboost-secondary"
    ).score;
    const adminScore = boostResults.find(
      (item) => item.id === "admin:primaryboost"
    ).score;
    const primaryScore = boostResults.find(
      (item) => item.id === "nav:primaryboost-primary"
    ).score;
    const contextualScore = boostResults.find(
      (item) => item.id === "ctx:primaryboost"
    ).score;

    assert.strictEqual(adminScore - secondaryScore, 10);
    assert.strictEqual(primaryScore - secondaryScore, 15);
    assert.strictEqual(contextualScore - secondaryScore, 20);
    assert.true(
      primaryScore > adminScore,
      "ranks primaryNav above admin when searching"
    );
    assert.true(
      primaryScore < contextualScore,
      "ranks primaryNav below contextual when searching"
    );

    const groupedNew = groupItems(getSyncItems({ query: "new", context }));
    const newKeys = groupedNew.map((group) => group.key);
    assert.true(
      newKeys.indexOf("navigation") < newKeys.indexOf("actions"),
      "orders navigation matches ahead of actions when searching"
    );
    assert.strictEqual(
      groupedNew[newKeys.indexOf("navigation")].items[0].id,
      "nav:new",
      "ranks primary nav:new first inside navigation for query 'new'"
    );
  });

  test("promotes groups with direct matches ahead of partial admin matches and caps topics at word tier", async function (assert) {
    resetUserSearchCache();
    updateCurrentUser({ id: 500, admin: true, moderator: false });
    this.owner
      .lookup("service:site")
      .set("categories", [
        { id: 7, name: "Dev", slug: "dev", color: "0088CC" },
      ]);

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
            category_id: 7,
            tags: [{ id: 1, name: "onboarding", slug: "onboarding" }],
          },
        ],
        users: [],
        groups: [],
      })
    );

    const asyncResults = await getAsyncItems({
      query: "elena",
      context: buildContext(this.owner),
    });
    assert.strictEqual(
      asyncResults.find((item) => item.id === "user:elena").matchTier,
      MATCH_TIER.DIRECT,
      "assigns DIRECT matchTier to exact username match"
    );
    const topicItem = asyncResults.find((item) => item.id === "topic:901");
    assert.strictEqual(
      topicItem.icon,
      "layer-group",
      "uses the layer-group sidebar topic icon for topic search results"
    );
    assert.strictEqual(
      topicItem.matchTier,
      MATCH_TIER.WORD,
      "caps topic prefix matches at WORD matchTier"
    );
    assert.strictEqual(
      topicItem.topic.category.name,
      "Dev",
      "attaches resolved category on the topic model"
    );
    assert.deepEqual(
      topicItem.topic.tags,
      [{ id: 1, name: "onboarding", slug: "onboarding" }],
      "preserves topic tags on the attached topic model"
    );

    const keys = groupItems([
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
    ]).map((group) => group.key);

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

    assert.deepEqual(
      groupItems([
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
      ]).map((group) => group.key),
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

      assert.strictEqual(userItem.url, undefined);
      assert.strictEqual(userItem.prefixType, "image");
      assert.deepEqual(
        userItem.children.map((child) => child.id),
        [
          "user:profile:elena",
          "user:message:elena",
          "user:admin:elena",
          "custom:user:elena",
        ]
      );
      assert.strictEqual(
        userItem.children.find((child) => child.id === "user:admin:elena").url,
        "/admin/users/42/elena"
      );

      await userItem.children
        .find((child) => child.id === "user:message:elena")
        .perform();
      assert.true(pmSpy.calledOnceWithMatch({ recipients: "elena" }));
      assert.strictEqual(pmSpy.firstCall.args[0].hasGroups, undefined);

      assert.strictEqual(groupItem.url, undefined);
      assert.deepEqual(
        groupItem.children.map((child) => child.id),
        [
          "group:view:team-elena",
          "group:message:team-elena",
          "group:manage:team-elena",
        ]
      );
      assert.strictEqual(
        groupItem.children.find(
          (child) => child.id === "group:manage:team-elena"
        ).url,
        "/g/team-elena/manage"
      );

      await groupItem.children
        .find((child) => child.id === "group:message:team-elena")
        .perform();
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
    assert.strictEqual(selfUserItem.url, "/u/elena");
    assert.strictEqual(selfUserItem.children, undefined);

    const restrictedNonAdminGroup = singleActionItems.find(
      (item) => item.id === "group:elena-admins-only"
    );
    assert.strictEqual(restrictedNonAdminGroup.url, "/g/elena-admins-only");
    assert.strictEqual(restrictedNonAdminGroup.children, undefined);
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
      const lastPostItem = getSyncItems({
        query: "last post",
        context,
      }).find((item) => item.id === "topic:last-post");

      assert.notStrictEqual(lastPostItem, undefined);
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
    this.owner.lookup("service:site-settings").tagging_enabled = true;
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

    assert.false(
      getSyncItems({ query: "> latest", context }).some(
        (item) => item.id === "nav:latest"
      ),
      "excludes navigation items when > command prefix is typed"
    );
    assert.false(
      (await getAsyncItems({ query: "> latest", context })).some(
        (item) => item.id === "search:all:latest"
      ),
      "skips default search provider when > command prefix is typed"
    );

    const bareCommandSync = getSyncItems({ query: ">", context });
    assert.true(bareCommandSync.length > 0);
    assert.true(
      bareCommandSync.every(
        (item) => item.group === "actions" || item.group === "contextual"
      ),
      "restricts bare > results to command and contextual items"
    );

    const entitySync = getSyncItems({ query: "#support", context });
    assert.false(
      entitySync.some(
        (item) => item.group === "navigation" || item.group === "actions"
      )
    );
    assert.true(entitySync.some((item) => item.id === "category:1"));
    assert.true(
      (await getAsyncItems({ query: "#monkey", context })).some(
        (item) => item.id === "tag:monkey"
      )
    );

    assert.strictEqual(
      getSyncItems({ query: "@elena", context }).length,
      0,
      "excludes sync items when @ user prefix is typed"
    );
    assert.true(
      (await getAsyncItems({ query: "@elena", context })).some(
        (item) => item.id === "user:elena"
      ),
      "returns user matches when @ prefix is typed"
    );
  });

  test("preserves locked layout order and filters stale async items across query refinement", function (assert) {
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
        makeItem("nav:shared", "Shared nav", "navigation", {
          url: "/shared-url",
          score: 50,
          matchTier: MATCH_TIER.PARTIAL,
        }),
        makeItem("admin:first", "Admin one", "admin", {
          url: "/admin/one",
          score: 10,
          matchTier: MATCH_TIER.PARTIAL,
        }),
        makeItem("admin:second", "Admin two", "admin", {
          url: "/admin/two",
          score: 20,
          matchTier: MATCH_TIER.PARTIAL,
        }),
        makeItem("admin:late-high", "Admin late high", "admin", {
          url: "/admin/late",
          score: 500,
          matchTier: MATCH_TIER.DIRECT,
        }),
        makeItem("user:elena", "elena", "users", {
          url: "/u/elena",
          score: 1000,
          matchTier: MATCH_TIER.DIRECT,
        }),
        makeItem("plugin:shared", "Plugin duplicate", "custom", {
          url: "/shared-url",
          prioritized: true,
          score: 900,
          matchTier: MATCH_TIER.DIRECT,
        }),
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

    const refined = filterStaleAsyncItems(previous, { query: "elen", context });
    assert.deepEqual(
      refined.map((item) => item.id),
      ["user:elena"],
      "keeps matching user items and drops non-matching and search fallback items"
    );
    assert.deepEqual(refined[0].labelSegments, [
      { text: "elen", match: true },
      { text: "a", match: false },
    ]);
    assert.deepEqual(
      filterStaleAsyncItems(previous, { query: "@elen", context }).map(
        (item) => item.id
      ),
      ["user:elena"],
      "honors @ prefix when filtering stale async items"
    );
    assert.strictEqual(
      filterStaleAsyncItems(previous, { query: "   ", context }).length,
      0,
      "clears all stale async items when query becomes empty"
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

    const byId = () =>
      Object.fromEntries(
        getSyncItems({ query: "#", context: buildContext(this.owner) }).map(
          (item) => [item.id, item]
        )
      );

    const enabled = byId();
    for (const [categoryKey, attrs] of [
      [
        "category:10",
        {
          prefixType: "icon",
          prefixValue: "shield-halved",
          prefixColor: "#E45735",
          prefixBadge: "category.restricted",
        },
      ],
      [
        "category:11",
        {
          prefixType: "emoji",
          prefixValue: "thought_balloon",
          prefixColor: undefined,
          prefixBadge: undefined,
        },
      ],
      [
        "category:12",
        {
          prefixType: "emoji",
          prefixValue: "shield",
          prefixBadge: "category.restricted",
        },
      ],
      [
        "category:13",
        {
          prefixType: "square",
          prefixValue: ["#8B5CF6"],
          color: "8B5CF6",
        },
      ],
      [
        "category:15",
        {
          prefixValue: ["#25AAE2", "#8B5CF6"],
          prefixBadge: "category.restricted",
        },
      ],
      ["category:16", { prefixType: "square", prefixValue: ["#0088CC"] }],
      ["category:17", { prefixType: "square", prefixValue: ["#3AB54A"] }],
    ]) {
      for (const [prop, expected] of Object.entries(attrs)) {
        assert.deepEqual(
          enabled[categoryKey][prop],
          expected,
          `${categoryKey}.${prop}`
        );
      }
    }

    siteSettings.enable_emoji = false;
    const disabled = byId();
    assert.strictEqual(
      disabled["category:11"].prefixType,
      "square",
      "falls back to square when enable_emoji is false"
    );
    assert.deepEqual(disabled["category:11"].prefixValue, ["#808281"]);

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

      const custom = byId();
      assert.strictEqual(custom["category:13"].prefixType, "square");
      assert.deepEqual(custom["category:13"].prefixValue, [
        "#112233",
        "#445566",
      ]);
      assert.strictEqual(custom["category:11"].prefixType, "icon");
      assert.strictEqual(custom["category:11"].prefixValue, "wrench");
      assert.strictEqual(custom["category:11"].prefixColor, "#ABCDEF");
      assert.strictEqual(custom["category:12"].prefixBadge, "shield");
    } finally {
      resetCustomCategorySectionLinkPrefix();
      resetCustomCategoryLockIcon();
    }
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

    for (const [settingValue, expectedLimit, label] of [
      [5, "5", "uses max_tag_search_results when lower than 6"],
      [3, "3", "respects lower max_tag_search_results settings"],
      [20, "6", "caps request limit at 6 when setting is higher"],
      [
        undefined,
        undefined,
        "omits limit when max_tag_search_results is unset",
      ],
    ]) {
      siteSettings.max_tag_search_results = settingValue;
      const items = await getAsyncItems({
        query: "#alpha",
        context: buildContext(this.owner),
      });
      assert.strictEqual(recordedLimits.at(-1), expectedLimit, label);
      assert.true(
        items.some((item) => item.id === "tag:alpha-tag"),
        `returns matched tag (${label})`
      );
    }
  });

  test("keeps server-returned accent-folded user and tag matches and ranks client matches higher", async function (assert) {
    resetUserSearchCache();
    this.owner.lookup("service:site-settings").tagging_enabled = true;

    pretender.get("/u/search/users", () =>
      response({
        users: [
          { id: 88, username: "jrivera", name: "José Rivera" },
          { id: 89, username: "joseph", name: "Joseph" },
        ],
        groups: [],
      })
    );
    pretender.get("/tags/filter/search", () =>
      response({
        results: [{ id: 91, name: "café", slug: "café" }],
      })
    );

    const context = buildContext(this.owner);

    const userItems = await getAsyncItems({ query: "@jose", context });
    assert.true(
      userItems.some((item) => item.id === "user:jrivera"),
      "keeps server-returned accent-folded user match"
    );
    assert.true(
      userItems.some((item) => item.id === "user:joseph"),
      "keeps client-matched user"
    );

    const userGroup = groupItems(userItems).find(
      (group) => group.key === "users"
    );
    assert.deepEqual(
      userGroup.items.map((item) => item.id),
      ["user:joseph", "user:jrivera"],
      "ranks client-matched user ahead of accent-folded server match"
    );

    const tagItems = await getAsyncItems({ query: "#cafe", context });
    assert.true(
      tagItems.some((item) => item.id === "tag:café"),
      "keeps server-returned accent-folded tag match"
    );
  });

  test("ranks user and group candidates before applying default palette limits", async function (assert) {
    resetUserSearchCache();

    pretender.get("/tags/filter/search", () => response({ results: [] }));
    pretender.get("/search/query", () =>
      response({ posts: [], topics: [], users: [], groups: [] })
    );
    pretender.get("/u/search/users", () =>
      response({
        users: [
          { id: 101, username: "u1", name: "Jón A" },
          { id: 102, username: "u2", name: "Jón B" },
          { id: 103, username: "u3", name: "Jón C" },
          { id: 104, username: "u4", name: "Jón D" },
          { id: 105, username: "u5", name: "Jón E" },
          { id: 106, username: "joseph", name: "Joseph" },
        ],
        groups: [
          { id: 201, name: "g1", full_name: "Jóns A" },
          { id: 202, name: "g2", full_name: "Jóns B" },
          { id: 203, name: "g3", full_name: "Jóns C" },
          { id: 204, name: "journalists", full_name: "Journalists" },
        ],
      })
    );

    const items = await getAsyncItems({
      query: "jo",
      context: buildContext(this.owner),
    });

    const userIds = items
      .filter((item) => item.group === "users")
      .map((item) => item.id);
    assert.deepEqual(
      userIds,
      ["user:joseph", "user:u1", "user:u2", "user:u3", "user:u4"],
      "ranks stronger user match before applying default 5-user limit"
    );

    const groupIds = items
      .filter((item) => item.group === "groups")
      .map((item) => item.id);
    assert.deepEqual(
      groupIds,
      ["group:journalists", "group:g1", "group:g2"],
      "ranks stronger group match before applying default 3-group limit"
    );
  });

  test("routes saved pm_only sidebar tags to userPrivateMessages.tags.show", async function (assert) {
    this.owner.lookup("service:site-settings").tagging_enabled = true;
    updateCurrentUser({
      username: "Alice",
      sidebar_tags: [
        { id: 10, name: "pm-secret", slug: "pm-secret", pm_only: true },
        { id: 11, name: "public-tag", slug: "public-tag", pm_only: false },
      ],
    });

    pretender.get("/tags/filter/search", () =>
      response({
        results: [{ id: 10, name: "pm-secret", slug: "pm-secret" }],
      })
    );

    const context = buildContext(this.owner);
    const pmTagItems = getSyncItems({ query: "#pm-secret", context });
    const publicTagItems = getSyncItems({ query: "#public-tag", context });

    assert.strictEqual(
      pmTagItems.find((item) => item.id === "tag:pm-secret")?.url,
      "/u/alice/messages/tags/pm-secret",
      "uses userPrivateMessages.tags.show route for pm_only sidebar tags"
    );
    assert.strictEqual(
      publicTagItems.find((item) => item.id === "tag:public-tag")?.url,
      "/tag/public-tag/11",
      "keeps public tag URL for non-pm_only sidebar tags"
    );

    const noRouterItems = getSyncItems({
      query: "pm-secret",
      context: { ...context, router: null },
    });
    assert.false(
      noRouterItems.some((item) => item.id === "tag:pm-secret"),
      "does not fall back to public tag URL when PM route cannot be resolved"
    );

    const asyncPmTagItems = await getAsyncItems({
      query: "#pm/secret",
      context,
    });
    assert.strictEqual(
      asyncPmTagItems.find((item) => item.id === "tag:pm-secret")?.url,
      "/u/alice/messages/tags/pm-secret",
      "routes async tag hits matching saved pm_only sidebar tags to userPrivateMessages.tags.show"
    );

    const noRouterAsyncItems = await getAsyncItems({
      query: "#pm/secret",
      context: {
        ...context,
        router: null,
        sessionCache: new Map(),
      },
    });
    assert.false(
      noRouterAsyncItems.some((item) => item.id === "tag:pm-secret"),
      "skips async pm_only tag hit when PM route cannot be resolved"
    );
  });

  test("caps tag matchTier at WORD so Commands stay ahead of matching tags", async function (assert) {
    this.owner.lookup("service:site-settings").tagging_enabled = true;
    const session = this.owner.lookup("service:session");
    session.darkModeAvailable = true;
    session.defaultColorSchemeIsDark = false;

    pretender.get("/tags/filter/search", () =>
      response({
        results: [
          { id: 92, name: "light", slug: "light" },
          { id: 93, name: "dark", slug: "dark" },
        ],
      })
    );
    pretender.get("/search/query", () =>
      response({ posts: [], topics: [], users: [], groups: [] })
    );

    const context = buildContext(this.owner);

    for (const query of ["light", "dark"]) {
      const syncItems = getSyncItems({ query, context });
      const asyncItems = await getAsyncItems({ query, context });
      const tagItem = asyncItems.find((item) => item.id === `tag:${query}`);

      assert.strictEqual(
        tagItem.matchTier,
        MATCH_TIER.WORD,
        `caps exact '${query}' tag match at WORD tier`
      );

      const groupKeys = groupItems([...syncItems, ...asyncItems]).map(
        (group) => group.key
      );
      assert.true(
        groupKeys.includes("actions"),
        `includes actions group for '${query}'`
      );
      assert.true(
        groupKeys.includes("tags"),
        `includes tags group for '${query}'`
      );
      assert.true(
        groupKeys.indexOf("actions") < groupKeys.indexOf("tags"),
        `keeps Commands above Tags for '${query}'`
      );
    }
  });

  test("falls back across locales when top menu filter translations are inherited", function (assert) {
    const previousLocale = I18n.locale;
    const hadEnGb = Object.hasOwn(I18n.translations, "en_GB");
    const previousEnGb = I18n.translations.en_GB;

    const siteSettings = this.owner.lookup("service:site-settings");
    siteSettings.top_menu = "latest|new|unread|unseen|top|hot";

    const site = this.owner.lookup("service:site");
    site.set("top_menu_items", [
      "latest",
      "new",
      "unread",
      "unseen",
      "top",
      "hot",
      "categories",
    ]);
    updateCurrentUser({ unified_new_enabled: true });

    try {
      I18n.locale = "en_GB";
      I18n.translations.en_GB = {
        js: {
          filters: {
            categories: { title: "Categories" },
          },
        },
      };

      const context = buildContext(this.owner);

      for (const [query, id] of [
        ["Latest", "nav:latest"],
        ["New", "nav:new"],
        ["Unseen", "nav:unseen"],
        ["Top", "nav:top"],
        ["Hot", "nav:hot"],
      ]) {
        assert.true(
          getSyncItems({ query, context }).some((item) => item.id === id),
          `discovers ${id} for query "${query}" on locale inheriting filters from en`
        );
      }

      assert.false(
        getSyncItems({ query: "Unread", context }).some(
          (item) => item.id === "nav:unread"
        ),
        "continues excluding Unread when unified_new_enabled is true"
      );
    } finally {
      I18n.locale = previousLocale;
      if (hadEnGb) {
        I18n.translations.en_GB = previousEnGb;
      } else {
        delete I18n.translations.en_GB;
      }
    }
  });

  test("surfaces prioritized composer actions and executes popup menu options when composer is open", async function (assert) {
    const closedItems = getSyncItems({
      query: "",
      context: buildContext(this.owner),
    });
    assert.false(
      closedItems.some((item) => item.group === "composer"),
      "omits composer actions when composer is closed"
    );

    const realComposer = this.owner.lookup("service:composer");
    const leafActionSpy = sinon.spy();
    const subActionSpy = sinon.spy();

    withPluginApi((api) => {
      api.addComposerToolbarPopupMenuOption({
        name: "custom-details",
        translatedLabel: "Insert custom details",
        icon: "caret-right",
        shortcut: "alt+d",
        condition: true,
        action: leafActionSpy,
      });
      api.addComposerToolbarPopupMenuOption({
        name: "hidden-opt",
        translatedLabel: "Hidden option",
        condition: false,
        action: () => {},
      });
      api.addComposerToolbarPopupMenuOption({
        name: "custom-sub",
        translatedLabel: "Custom submenu",
        icon: ({ state }) => (state?.inWrap ? "check" : "folder"),
        condition: true,
        submenu: [
          {
            name: "sub-leaf",
            translatedTitle: "Sub leaf title",
            condition: true,
            action: subActionSpy,
          },
        ],
      });
    });

    realComposer.set("model", {
      viewOpenOrFullscreen: true,
      composeState: "fullscreen",
    });

    try {
      const storeToolbarState = sinon.spy();
      const onPopupMenuAction = sinon.spy((option, event) => {
        if (typeof option.action === "function") {
          option.action(event);
        }
      });
      const togglePreview = sinon.spy();
      const toggleFullscreen = sinon.spy();
      const toolbarEvent = {
        state: { inWrap: true },
        selected: { start: 0, end: 0, value: "" },
        getText: () => "hello",
      };

      const composerContext = {
        ...buildContext(this.owner, { composerToolbarEvent: toolbarEvent }),
        composer: {
          model: realComposer.model,
          allowPreview: true,
          allowUpload: false,
          popupMenuOptions: realComposer.popupMenuOptions,
          createToolbarEvent: () => null,
          storeToolbarState,
          onPopupMenuAction,
          togglePreview,
          toggleFullscreen,
        },
      };

      const emptyGroups = groupItems(
        getSyncItems({ query: "", context: composerContext })
      );
      assert.strictEqual(
        emptyGroups[0]?.key,
        "composer",
        "places composer group first ahead of navigation and actions"
      );

      const detailsItems = getSyncItems({
        query: "custom details",
        context: composerContext,
      });
      const customDetailsItem = detailsItems.find(
        (item) => item.id === "composer:popup:custom-details"
      );
      assert.strictEqual(
        customDetailsItem?.shortcut,
        "mod+alt+d",
        "prepends mod+ to popup menu option shortcuts to match DEditor bindings"
      );

      const hiddenItems = getSyncItems({
        query: "hidden option",
        context: composerContext,
      });
      assert.false(
        hiddenItems.some((item) => item.id === "composer:popup:hidden-opt"),
        "excludes popup menu options whose condition is false"
      );

      const submenuItem = getSyncItems({
        query: "custom submenu",
        context: composerContext,
      }).find((item) => item.id === "composer:popup:custom-sub");
      assert.strictEqual(
        submenuItem?.icon,
        "check",
        "resolves function-based popup icons using toolbar state"
      );
      assert.strictEqual(
        submenuItem?.children?.[0]?.id,
        "composer:popup:sub-leaf",
        "maps submenu entries into command center children"
      );
      assert.strictEqual(
        submenuItem?.children?.[0]?.label,
        "Sub leaf title",
        "falls back to translatedTitle when popup label is omitted"
      );

      const insertLinkItem = getSyncItems({
        query: "insert link",
        context: composerContext,
      }).find((item) => item.id === "composer:insert-link");
      assert.strictEqual(
        insertLinkItem?.shortcut,
        "mod+k",
        "exposes composer insert-link action with mod+k shortcut"
      );
      assert.true(
        getSyncItems({
          query: "add a link to a topic",
          context: composerContext,
        }).some((item) => item.id === "composer:insert-link"),
        "matches composer insert-link action when searching for adding a topic link"
      );

      await executeItem(customDetailsItem, composerContext);
      assert.true(
        storeToolbarState.calledOnceWithExactly(toolbarEvent),
        "stores snapshotted toolbar state before running popup action"
      );
      assert.true(
        onPopupMenuAction.calledOnce,
        "dispatches popup action through composer service"
      );
      assert.strictEqual(
        onPopupMenuAction.firstCall.args[1],
        toolbarEvent,
        "passes snapshotted toolbarEvent even when createToolbarEvent returns null"
      );
      assert.true(
        leafActionSpy.calledOnceWithExactly(toolbarEvent),
        "invokes custom popup option action with snapshotted toolbarEvent"
      );
    } finally {
      realComposer.set("model", null);
      clearPopupMenuOptions();
    }
  });

  test("hides editor-dependent composer actions when no editor is registered", async function (assert) {
    const realComposer = this.owner.lookup("service:composer");
    realComposer.set("model", {
      viewOpenOrFullscreen: true,
      composeState: "open",
    });

    const existingUploader = document.getElementById("file-uploader");
    let tempUploader = null;
    if (!existingUploader) {
      tempUploader = document.createElement("input");
      tempUploader.id = "file-uploader";
      tempUploader.type = "file";
      document.body.appendChild(tempUploader);
    }

    try {
      const noEditorComposer = {
        model: realComposer.model,
        allowPreview: true,
        allowUpload: true,
        popupMenuOptions: realComposer.popupMenuOptions,
        createToolbarEvent: () => null,
        togglePreview: () => {},
        toggleFullscreen: () => {},
      };

      const noEditorContext = {
        ...buildContext(this.owner, { composerToolbarEvent: null }),
        composer: noEditorComposer,
      };

      const noEditorIds = getSyncItems({
        query: "",
        context: noEditorContext,
      }).map((item) => item.id);

      assert.false(
        noEditorIds.includes("composer:insert-link"),
        "hides insert-link on empty query when no editor is registered"
      );
      assert.false(
        noEditorIds.some((id) => id.startsWith("composer:popup:")),
        "hides popup menu options on empty query when no editor is registered"
      );
      assert.false(
        getSyncItems({ query: "insert table", context: noEditorContext }).some(
          (item) => item.id === "composer:popup:toggle-spreadsheet"
        ),
        "hides insert-table search match when no editor is registered"
      );
      assert.false(
        getSyncItems({ query: "upload file", context: noEditorContext }).some(
          (item) => item.id === "composer:upload-file"
        ),
        "hides upload-file search match when no editor is registered"
      );
      assert.true(
        noEditorIds.includes("composer:toggle-preview"),
        "keeps toggle-preview available without an editor"
      );
      assert.true(
        noEditorIds.includes("composer:toggle-fullscreen"),
        "keeps toggle-fullscreen available without an editor"
      );

      const withEditorContext = {
        ...buildContext(this.owner, {
          composerToolbarEvent: {
            state: {},
            selected: { start: 0, end: 0, value: "" },
            getText: () => "",
          },
        }),
        composer: noEditorComposer,
      };

      assert.true(
        getSyncItems({
          query: "insert table",
          context: withEditorContext,
        }).some((item) => item.id === "composer:popup:toggle-spreadsheet"),
        "includes insert-table when an editor is registered"
      );
      assert.true(
        getSyncItems({ query: "upload file", context: withEditorContext }).some(
          (item) => item.id === "composer:upload-file"
        ),
        "includes upload-file when an editor is registered"
      );
    } finally {
      realComposer.set("model", null);
      tempUploader?.remove();
    }
  });

  test("exposes minimize, discard, save-and-close, and toggle actions for open and minimized composer states", async function (assert) {
    const shrinkSpy = sinon.spy();
    const unshrinkSpy = sinon.spy();
    const focusSpy = sinon.spy();
    const cancelSpy = sinon.spy();
    const saveAndCloseSpy = sinon.spy();
    const toggleFullscreenSpy = sinon.spy();
    const baseComposer = {
      allowPreview: true,
      showPreview: true,
      shrink: shrinkSpy,
      unshrink: unshrinkSpy,
      focusComposer: focusSpy,
      cancelComposer: cancelSpy,
      saveAndCloseComposer: saveAndCloseSpy,
      toggleFullscreen: toggleFullscreenSpy,
      togglePreview: () => {},
      createToolbarEvent: () => null,
      popupMenuOptions: [],
    };

    const openContext = {
      ...buildContext(this.owner),
      composer: {
        ...baseComposer,
        model: {
          composeState: "open",
          viewOpenOrFullscreen: true,
          viewFullscreen: false,
          viewDraft: false,
          anyDirty: true,
          editingPost: false,
        },
      },
    };
    const openItems = getSyncItems({ query: "", context: openContext });
    const openById = new Map(openItems.map((item) => [item.id, item]));
    assert.strictEqual(
      openById.get("composer:minimize")?.label,
      "Minimize composer"
    );
    assert.strictEqual(
      openById.get("composer:discard")?.label,
      "Discard draft"
    );
    assert.strictEqual(
      openById.get("composer:save-and-close")?.label,
      "Save draft and close"
    );
    assert.strictEqual(
      openById.get("composer:toggle-preview")?.label,
      "Hide preview"
    );
    assert.strictEqual(
      openById.get("composer:toggle-fullscreen")?.label,
      "Enter fullscreen composer"
    );

    await executeItem(openById.get("composer:minimize"), openContext);
    await executeItem(openById.get("composer:discard"), openContext);
    await executeItem(openById.get("composer:save-and-close"), openContext);
    assert.true(shrinkSpy.calledOnce, "calls shrink for minimize");
    assert.true(cancelSpy.calledOnce, "calls cancelComposer for discard");
    assert.true(
      saveAndCloseSpy.calledOnce,
      "calls saveAndCloseComposer for save and close"
    );

    const fullscreenEditContext = {
      ...buildContext(this.owner),
      composer: {
        ...baseComposer,
        showPreview: false,
        model: {
          composeState: "fullscreen",
          viewOpenOrFullscreen: true,
          viewFullscreen: true,
          viewDraft: false,
          anyDirty: true,
          editingPost: true,
        },
      },
    };
    const fullscreenById = new Map(
      getSyncItems({ query: "", context: fullscreenEditContext }).map(
        (item) => [item.id, item]
      )
    );
    assert.strictEqual(
      fullscreenById.get("composer:toggle-fullscreen")?.label,
      "Exit fullscreen composer"
    );
    assert.strictEqual(
      fullscreenById.get("composer:toggle-preview")?.label,
      "Show preview"
    );
    assert.strictEqual(
      fullscreenById.get("composer:discard")?.label,
      "Discard changes"
    );

    cancelSpy.resetHistory();
    saveAndCloseSpy.resetHistory();
    const minimizedContext = {
      ...buildContext(this.owner),
      composer: {
        ...baseComposer,
        model: {
          composeState: "draft",
          viewOpenOrFullscreen: false,
          viewFullscreen: false,
          viewDraft: true,
          anyDirty: true,
          editingPost: false,
        },
      },
    };
    const minimizedItems = getSyncItems({
      query: "",
      context: minimizedContext,
    });
    const minimizedById = new Map(
      minimizedItems.map((item) => [item.id, item])
    );
    assert.false(minimizedById.has("composer:insert-link"));
    assert.false(minimizedById.has("composer:minimize"));
    assert.false(minimizedById.has("composer:toggle-preview"));
    assert.strictEqual(
      minimizedById.get("composer:resume-draft")?.group,
      "composer"
    );
    assert.strictEqual(
      minimizedById.get("composer:toggle-fullscreen")?.label,
      "Enter fullscreen composer"
    );
    assert.true(minimizedById.has("composer:save-and-close"));
    assert.true(minimizedById.has("composer:discard"));

    await executeItem(
      minimizedById.get("composer:resume-draft"),
      minimizedContext
    );
    assert.true(unshrinkSpy.calledOnce, "calls unshrink when resuming draft");
    assert.true(focusSpy.calledOnce, "focuses composer when resuming draft");

    unshrinkSpy.resetHistory();
    focusSpy.resetHistory();
    await executeItem(
      minimizedById.get("composer:toggle-fullscreen"),
      minimizedContext
    );
    assert.true(
      unshrinkSpy.calledBefore(toggleFullscreenSpy),
      "unshrinks minimized composer before toggling fullscreen"
    );
    assert.true(
      toggleFullscreenSpy.calledOnce,
      "calls toggleFullscreen when opening minimized draft in fullscreen"
    );
    assert.true(
      focusSpy.calledOnce,
      "focuses composer when opening minimized draft in fullscreen"
    );

    await executeItem(
      minimizedById.get("composer:save-and-close"),
      minimizedContext
    );
    await executeItem(minimizedById.get("composer:discard"), minimizedContext);
    assert.true(saveAndCloseSpy.calledOnce, "saves and closes minimized draft");
    assert.true(cancelSpy.calledOnce, "discards minimized draft");

    const cleanContext = {
      ...buildContext(this.owner),
      composer: {
        ...baseComposer,
        model: {
          composeState: "open",
          viewOpenOrFullscreen: true,
          viewDraft: false,
          anyDirty: false,
        },
      },
    };
    const cleanIds = getSyncItems({ query: "", context: cleanContext }).map(
      (item) => item.id
    );
    assert.false(
      cleanIds.includes("composer:save-and-close"),
      "omits save-and-close when composer is clean"
    );
    assert.true(
      cleanIds.includes("composer:discard"),
      "keeps discard when composer is clean"
    );

    const savingContext = {
      ...buildContext(this.owner),
      composer: {
        ...baseComposer,
        model: {
          composeState: "saving",
          viewOpenOrFullscreen: false,
          viewDraft: false,
        },
      },
    };
    assert.false(
      getSyncItems({ query: "", context: savingContext }).some(
        (item) => item.group === "composer"
      ),
      "omits composer actions while saving"
    );
  });

  test("keeps Recent heading distinct from plugin groupLabel and preserves core group labels", async function (assert) {
    sinon.stub(DiscourseURL, "routeTo");

    registerCommandCenterProvider({
      id: "chat-like-recents-provider",
      modes: ["default"],
      getItems() {
        return [
          ...Array.from({ length: 6 }, (_, index) =>
            makeItem(
              `chat:channel:${index + 1}`,
              `Channel ${index + 1}`,
              "chat",
              {
                url: `/chat/c/channel-${index + 1}/${index + 1}`,
                groupLabel: "Chat",
                prioritized: true,
              }
            )
          ),
          makeItem("chat:channel:7", "Overflow Channel", "chat", {
            url: "/chat/c/overflow/7",
            groupLabel: "Chat",
          }),
        ];
      },
    });

    await executeItem(
      {
        id: "chat:channel:7",
        label: "Overflow Channel",
        url: "/chat/c/overflow/7",
        group: "chat",
        groupLabel: "Chat",
      },
      { owner: this.owner }
    );

    const emptyResults = getSyncItems({
      query: "",
      context: buildContext(this.owner),
    });
    const recentItem = emptyResults.find(
      (item) => item.group === "recent" && item.id === "chat:channel:7"
    );
    assert.strictEqual(
      recentItem?.groupLabel,
      undefined,
      "clears plugin groupLabel when promoting a live item into recent"
    );

    const grouped = groupItems(emptyResults);
    const recentGroup = grouped.find((group) => group.key === "recent");
    const chatGroup = grouped.find((group) => group.key === "chat");
    assert.strictEqual(
      chatGroup?.label,
      "Chat",
      "keeps plugin label on the chat group"
    );
    assert.strictEqual(
      recentGroup?.label,
      i18n("command_center.groups.recent"),
      "uses the Recent group heading instead of duplicating Chat"
    );

    const coreLabelOverride = groupItems([
      makeItem("nav:override", "Latest", "navigation", {
        url: "/latest",
        groupLabel: "Wrong Heading",
      }),
    ]);
    assert.strictEqual(
      coreLabelOverride[0]?.label,
      i18n("command_center.groups.navigation"),
      "ignores custom groupLabel overrides on core groups"
    );
  });

  test("uses exclude_topics /search/query for anonymous users without calling tag or user endpoints", async function (assert) {
    const siteSettings = this.owner.lookup("service:site-settings");
    siteSettings.tagging_enabled = true;
    siteSettings.min_search_term_length = 2;

    let tagSearchRequests = 0;
    let userSearchRequests = 0;
    const searchQueryRequests = [];

    pretender.get("/tags/filter/search", () => {
      tagSearchRequests++;
      return response({ results: [] });
    });
    pretender.get("/u/search/users", () => {
      userSearchRequests++;
      return response({ users: [], groups: [] });
    });
    pretender.get("/search/query", (request) => {
      searchQueryRequests.push(request.queryParams);
      return response({
        posts: [{ id: 1, topic_id: 99 }],
        topics: [{ id: 99, title: "Monkey topic", slug: "monkey-topic" }],
        tags: [{ id: 5, name: "monkey-tag", slug: "monkey-tag" }],
        users: [
          {
            id: 42,
            username: "monkey_user",
            name: "Monkey User",
            avatar_template:
              "/letter_avatar_proxy/v4/letter/m/8c91f0/{size}.png",
          },
        ],
        groups: [
          {
            id: 7,
            name: "monkey-team",
            full_name: "Monkey Team",
          },
        ],
        categories: [],
        grouped_search_result: {},
      });
    });

    const baseContext = buildContext(this.owner);
    const anonContext = {
      ...baseContext,
      currentUser: null,
      site: { ...baseContext.site, can_search: true },
      sessionCache: new Map(),
    };

    const items = await getAsyncItems({
      query: "monkey",
      context: anonContext,
    });

    assert.strictEqual(
      tagSearchRequests,
      0,
      "does not request /tags/filter/search when anonymous"
    );
    assert.strictEqual(
      userSearchRequests,
      0,
      "does not request /u/search/users when anonymous"
    );
    assert.strictEqual(
      searchQueryRequests.length,
      1,
      "issues one /search/query request"
    );
    assert.strictEqual(
      searchQueryRequests[0].type_filter,
      "exclude_topics",
      "sends type_filter=exclude_topics when anonymous"
    );
    assert.true(
      items.some((item) => item.id === "tag:monkey-tag"),
      "maps tags from exclude_topics search response"
    );
    assert.true(
      items.some((item) => item.id === "user:monkey_user"),
      "maps users from exclude_topics search response"
    );
    assert.true(
      items.some((item) => item.id === "group:monkey-team"),
      "maps groups from exclude_topics search response"
    );
    assert.true(
      items.some((item) => item.id === "search:all:monkey"),
      "includes full-page search fallback on default queries"
    );
    assert.false(
      items.some((item) => item.group === "topics"),
      "does not return topic results when exclude_topics is active"
    );

    const prefixedTagItems = await getAsyncItems({
      query: "#monkey",
      context: anonContext,
    });
    assert.strictEqual(
      searchQueryRequests.length,
      1,
      "reuses sessionCache for repeat exclude_topics queries"
    );
    assert.true(
      prefixedTagItems.some((item) => item.id === "tag:monkey-tag"),
      "supports # tag prefix for anonymous users"
    );
    assert.false(
      prefixedTagItems.some((item) => item.id === "search:all:monkey"),
      "omits search:all fallback for prefixed # queries"
    );

    const prefixedUserItems = await getAsyncItems({
      query: "@monkey",
      context: anonContext,
    });
    assert.true(
      prefixedUserItems.some((item) => item.id === "user:monkey_user"),
      "supports @ user prefix for anonymous users"
    );
    assert.false(
      prefixedUserItems.some((item) => item.id === "search:all:monkey"),
      "omits search:all fallback for prefixed @ queries"
    );

    const noSearchContext = {
      ...anonContext,
      site: { ...anonContext.site, can_search: false },
      topic: {
        id: 123,
        url: "/t/example/123",
        details: {},
      },
      sessionCache: new Map(),
    };
    const noSearchAsync = await getAsyncItems({
      query: "monkey",
      context: noSearchContext,
    });
    assert.strictEqual(
      searchQueryRequests.length,
      1,
      "skips /search/query when site.can_search is false"
    );
    assert.strictEqual(
      noSearchAsync.length,
      0,
      "returns no async search items or fallback when site.can_search is false"
    );

    const noSearchSync = getSyncItems({
      query: "",
      context: noSearchContext,
    });
    assert.false(
      noSearchSync.some((item) => item.id === "topic:search-in-topic"),
      "hides search-this-topic action when site.can_search is false"
    );
  });

  test("gates search requests and full-page fallback on siteSettings.min_search_term_length", async function (assert) {
    resetUserSearchCache();
    const siteSettings = this.owner.lookup("service:site-settings");
    siteSettings.tagging_enabled = true;

    const searchQueryRequests = [];

    pretender.get("/tags/filter/search", () => response({ results: [] }));
    pretender.get("/u/search/users", () => response({ users: [], groups: [] }));
    pretender.get("/search/query", (request) => {
      searchQueryRequests.push(request.queryParams);
      return response({
        posts: [],
        topics: [{ id: 501, title: "猫 discussion", slug: "cat-discussion" }],
        tags: [{ id: 8, name: "猫", slug: "cat" }],
        users: [],
        groups: [],
        categories: [],
        grouped_search_result: {},
      });
    });

    const baseContext = buildContext(this.owner);
    const anonContext = {
      ...baseContext,
      currentUser: null,
      site: { ...baseContext.site, can_search: true },
      sessionCache: new Map(),
    };

    siteSettings.min_search_term_length = 3;

    const shortLoggedInItems = await getAsyncItems({
      query: "go",
      context: buildContext(this.owner),
    });
    assert.false(
      shortLoggedInItems.some((item) => item.id === "search:all:go"),
      "omits search:all fallback when query is shorter than min_search_term_length for logged-in users"
    );

    const shortAnonItems = await getAsyncItems({
      query: "go",
      context: anonContext,
    });
    assert.deepEqual(
      shortAnonItems,
      [],
      "returns no async items when query is shorter than min_search_term_length for anonymous visitors"
    );
    assert.strictEqual(
      searchQueryRequests.length,
      0,
      "does not request /search/query below min_search_term_length"
    );

    siteSettings.min_search_term_length = 1;

    const singleCharAnonItems = await getAsyncItems({
      query: "猫",
      context: { ...anonContext, sessionCache: new Map() },
    });
    assert.strictEqual(
      searchQueryRequests.length,
      1,
      "issues /search/query for 1-char query when min_search_term_length is 1 (anonymous)"
    );
    assert.strictEqual(
      searchQueryRequests[0].type_filter,
      "exclude_topics",
      "keeps type_filter=exclude_topics for 1-char anonymous search"
    );
    assert.true(
      singleCharAnonItems.some((item) => item.id === "tag:猫"),
      "returns tag result from 1-char anonymous search"
    );
    assert.true(
      singleCharAnonItems.some((item) => item.id === "search:all:猫"),
      "returns search:all fallback for 1-char anonymous search when min_search_term_length is 1"
    );

    const singleCharLoggedInItems = await getAsyncItems({
      query: "猫",
      context: buildContext(this.owner),
    });
    assert.strictEqual(
      searchQueryRequests.length,
      2,
      "issues /search/query for 1-char query when min_search_term_length is 1 (logged-in)"
    );
    assert.strictEqual(
      searchQueryRequests[1].type_filter,
      undefined,
      "does not set type_filter for logged-in search"
    );
    const singleCharTopic = singleCharLoggedInItems.find(
      (item) => item.id === "topic:501"
    );
    assert.strictEqual(
      singleCharTopic?.icon,
      "layer-group",
      "returns topic result with layer-group icon for 1-char logged-in search"
    );
    assert.true(
      singleCharLoggedInItems.some((item) => item.id === "search:all:猫"),
      "returns search:all fallback for 1-char logged-in search when min_search_term_length is 1"
    );
  });

  test("records sync perform-only actions in recents without storing labels, and ignores async or submenu items", function (assert) {
    const keyValueStore = this.owner.lookup("service:key-value-store");

    const syncAction = makeItem(
      "action:toggle-sidebar",
      "Toggle sidebar",
      "actions",
      {
        perform: () => {},
      }
    );
    const asyncTopic = makeItem("topic:999", "Async topic", "topics", {
      url: "/t/async-topic/999",
      _async: true,
    });
    const subMenuItem = makeItem("sub:1", "Submenu choice", "actions", {
      url: "/sub/1",
      _submenuPick: true,
    });
    const contextualItem = makeItem(
      "topic:reply",
      "Reply to topic",
      "contextual",
      {
        perform: () => {},
      }
    );

    recordSelection(syncAction, keyValueStore);
    recordSelection(asyncTopic, keyValueStore);
    recordSelection(subMenuItem, keyValueStore);
    recordSelection(contextualItem, keyValueStore);

    const recents = getRecentItems(keyValueStore);
    assert.deepEqual(
      recents.map((item) => item.id),
      ["action:toggle-sidebar"],
      "keeps sync perform-only action in recents and skips async, submenu, and contextual items"
    );
    assert.strictEqual(
      recents[0].url,
      undefined,
      "does not synthesize a fake URL for perform-only action recents"
    );

    const parsed = keyValueStore.getObject("command-center-recents:/:anon");
    assert.strictEqual(
      parsed.recents[0].label,
      undefined,
      "never persists item label in localStorage"
    );
    assert.strictEqual(
      parsed.counts["topic:999"]?.count,
      1,
      "still tracks frecency count for async selections"
    );
    assert.strictEqual(
      parsed.counts["action:toggle-sidebar"]?.count,
      1,
      "tracks frecency count for sync action selections"
    );
  });

  test("does not record static submenu picks in recents", function (assert) {
    const keyValueStore = this.owner.lookup("service:key-value-store");

    const parent = sanitizeItem({
      id: "action:switch-language",
      label: "Switch language",
      children: [
        {
          id: "action:language:en",
          label: "English",
          perform: () => {},
        },
        {
          id: "action:language:de",
          label: "Deutsch",
          children: [
            {
              id: "action:language:de-formal",
              label: "Deutsch (formal)",
              perform: () => {},
            },
          ],
        },
      ],
    });

    assert.strictEqual(
      parent._submenuPick,
      undefined,
      "parent submenu action is not flagged"
    );
    assert.true(
      parent.children.every((child) => child._submenuPick),
      "static children are flagged as submenu picks"
    );
    assert.true(
      parent.children[1].children.every((child) => child._submenuPick),
      "nested static children are flagged as submenu picks"
    );

    recordSelection(parent.children[0], keyValueStore);
    recordSelection(parent.children[1].children[0], keyValueStore);

    assert.deepEqual(
      getRecentItems(keyValueStore).map((item) => item.id),
      [],
      "submenu picks do not enter recents"
    );
  });

  test("sanitizes badgeCount and badgeHighlight on items", function (assert) {
    const valid = sanitizeItem({
      id: "chat:ch:1",
      label: "General",
      url: "/chat/c/general/1",
      badgeCount: 12,
      badgeHighlight: true,
    });
    assert.strictEqual(
      valid.badgeCount,
      12,
      "preserves positive integer badge"
    );
    assert.true(valid.badgeHighlight, "preserves boolean highlight");

    const invalid = sanitizeItem({
      id: "chat:ch:2",
      label: "Zero",
      url: "/chat/c/zero/2",
      badgeCount: 0,
      badgeHighlight: "yes",
    });
    assert.strictEqual(
      invalid.badgeCount,
      undefined,
      "drops non-positive badge"
    );
    assert.strictEqual(
      invalid.badgeHighlight,
      undefined,
      "drops non-boolean badgeHighlight"
    );
  });

  test("evaluates sync and async getSubMenuItems with filtering, preserveOrder, and abort support", async function (assert) {
    const context = buildContext(this.owner);

    const syncSubMenu = {
      id: "menu:sync",
      getChildren: () => [
        { id: "c:1", label: "Watching", perform: () => {} },
        { id: "c:2", label: "Muted", perform: () => {} },
      ],
    };

    const allSync = await getSubMenuItems(syncSubMenu, { query: "", context });
    assert.deepEqual(
      allSync.map((i) => i.id),
      ["c:1", "c:2"],
      "returns all sync getChildren items on empty query"
    );

    const filteredSync = await getSubMenuItems(syncSubMenu, {
      query: "watch",
      context,
    });
    assert.deepEqual(
      filteredSync.map((i) => i.id),
      ["c:1"],
      "filters and highlights sync getChildren items by query"
    );

    const asyncSubMenu = {
      id: "menu:async",
      getChildren: async (query) => [
        {
          id: "dyn:a",
          label: "First Choice",
          matchAll: true,
          preserveOrder: true,
          url: "/a",
        },
        {
          id: "dyn:b",
          label: `Second ${query}`,
          matchAll: true,
          preserveOrder: true,
          url: "/b",
        },
      ],
    };

    const ordered = await getSubMenuItems(asyncSubMenu, {
      query: "Second",
      context,
    });
    assert.deepEqual(
      ordered.map((i) => i.id),
      ["dyn:a", "dyn:b"],
      "respects matchAll and preserveOrder for async server-ranked results"
    );

    const controller = new AbortController();
    controller.abort();
    const aborted = await getSubMenuItems(asyncSubMenu, {
      query: "Second",
      context,
      signal: controller.signal,
    });
    assert.deepEqual(aborted, [], "returns empty list when aborted");

    const throwingSubMenu = {
      id: "menu:err",
      getChildren: async () => {
        throw new Error("boom");
      },
    };
    assert.deepEqual(
      await getSubMenuItems(throwingSubMenu, { query: "", context }),
      [],
      "returns empty list if getChildren rejects"
    );
  });

  test("registers personal, topic, category, and tag actions with submenus", async function (assert) {
    logIn(this.owner);
    updateCurrentUser({
      username: "alice",
      can_send_private_messages: true,
      can_create_topic: true,
      can_edit_tags: true,
      moderator: true,
      admin: true,
      draft_count: 1,
      all_unread_notifications_count: 3,
      status: { description: "Focus", emoji: "computer" },
      user_option: {
        enable_defer: true,
        hide_presence: false,
      },
    });
    this.owner.lookup("service:site").set("can_tag_topics", true);
    const siteSettings = this.owner.lookup("service:site-settings");
    siteSettings.tagging_enabled = true;
    siteSettings.allow_user_locale = true;
    siteSettings.set_locale_by_cookie = true;
    siteSettings.enable_user_status = true;

    const context = {
      ...buildContext(this.owner),
      composer: {
        model: {
          viewOpenOrFullscreen: false,
          viewDraft: true,
          composeState: "draft",
        },
      },
    };
    for (const [query, expectedId] of [
      ["resume", "composer:resume-draft"],
      ["status", "action:set-status"],
      ["disturb", "action:do-not-disturb"],
      ["presence", "action:toggle-presence"],
      ["mark all notifications", "action:mark-notifications-read"],
    ]) {
      const personalItems = getSyncItems({ query, context });
      assert.true(
        personalItems.some((item) => item.id === expectedId),
        `includes ${expectedId} personal action`
      );
    }

    let editCalled = false;
    const topic = {
      id: 77,
      title: "Topic 77",
      category_id: 1,
      tags: [{ id: 1, name: "existing" }],
      highest_post_number: 25,
      isPrivateMessage: false,
      details: {
        can_create_post: true,
        can_edit: true,
        can_flag_topic: true,
        can_delete: true,
        can_close_topic: true,
        can_pin_unpin_topic: true,
        can_archive_topic: true,
        can_toggle_topic_visibility: true,
        can_convert_topic: true,
      },
    };

    const topicControllerStub = {
      model: topic,
      send(action) {
        if (action === "editTopic") {
          editCalled = true;
        }
      },
      print() {},
    };
    const origLookup = context.owner.lookup.bind(context.owner);
    sinon.stub(context.owner, "lookup").callsFake((name) => {
      if (name === "controller:topic") {
        return topicControllerStub;
      }
      return origLookup(name);
    });

    const topicItems = getSyncItems({
      query: "",
      context: { ...context, topic },
    });

    for (const id of [
      "topic:edit",
      "topic:move-to-category",
      "topic:add-tag",
      "topic:jump-to-post",
      "topic:search-in-topic",
      "topic:flag",
      "topic:print",
      "topic:timer",
      "topic:delete",
      "topic:convert",
      "topic:slow-mode",
      "topic:reset-bump",
      "topic:change-timestamp",
      "topic:moderation-history",
    ]) {
      assert.true(
        topicItems.some((item) => item.id === id),
        `includes contextual ${id} action`
      );
    }

    const editAction = topicItems.find((item) => item.id === "topic:edit");
    editAction.perform();
    assert.true(editCalled, "triggers topic edit action");

    const jumpItem = topicItems.find(
      (item) => item.id === "topic:jump-to-post"
    );
    const jumpChildren = await getSubMenuItems(jumpItem, {
      query: "12",
      context,
    });
    assert.true(
      jumpChildren.some((item) => item.id === "topic:jump-post:12"),
      "builds parameterized jump-to-post #12 entry"
    );

    const cat = {
      id: 5,
      name: "Support",
      slug: "support",
      color: "0088cc",
      notification_level: 1,
      setNotification() {},
    };
    const categoryItems = getSyncItems({
      query: "",
      context: { ...context, category: cat },
    });
    for (const id of [
      "category:notifications:5",
      "category:search:5",
      "category:copy-link:5",
    ]) {
      assert.true(
        categoryItems.some((item) => item.id === id),
        `includes category action ${id}`
      );
    }

    const tagContext = {
      ...context,
      routeName: "tag.show",
      tag: { name: "bugs", slug: "bugs", id: 9 },
      router: {
        urlFor: (...args) => context.router.urlFor(...args),
        currentRoute: {
          attributes: {
            tagNotification: {
              notification_level: 1,
              update: async () => ({}),
            },
          },
        },
      },
    };
    const tagItems = getSyncItems({ query: "", context: tagContext });
    for (const id of [
      "tag:new-topic:bugs",
      "tag:notifications:bugs",
      "tag:search:bugs",
      "tag:copy-link:bugs",
      "tag:edit:bugs",
    ]) {
      assert.true(
        tagItems.some((item) => item.id === id),
        `includes tag action ${id}`
      );
    }

    context.owner.lookup.restore();
  });

  test("handles topic search labeling, tag permissions, category no-op, and action errors", async function (assert) {
    logIn(this.owner);
    updateCurrentUser({
      username: "alice",
      user_option: { hide_presence: false },
      status: { description: "Focus", emoji: "computer" },
    });

    const site = this.owner.lookup("service:site");
    const siteSettings = this.owner.lookup("service:site-settings");
    const currentUser = this.owner.lookup("service:current-user");
    const dialog = this.owner.lookup("service:dialog");
    const userStatus = this.owner.lookup("service:user-status");

    siteSettings.tagging_enabled = true;
    siteSettings.enable_user_status = true;
    site.set("can_tag_topics", false);
    site.set("categories", [
      { id: 5, name: "Support", slug: "support", canCreateTopic: true },
      { id: 6, name: "Meta", slug: "meta", canCreateTopic: true },
    ]);

    let tagSearchParams = null;
    pretender.get("/tags/filter/search", (request) => {
      tagSearchParams = request.queryParams;
      return response({ results: [{ id: 2, name: "bug", slug: "bug" }] });
    });
    pretender.get("/search/query", () =>
      response({
        posts: [
          {
            id: 99,
            topic_id: 77,
            post_number: 4,
            username: "bob",
            blurb: "Search hit",
          },
        ],
        topics: [{ id: 77, title: "Topic 77", slug: "topic-77" }],
        users: [],
        categories: [],
        tags: [],
      })
    );

    const failure = {
      jqXHR: { status: 500, responseJSON: { errors: ["boom"] } },
    };
    const topic = {
      id: 77,
      title: "Topic 77",
      slug: "topic-77",
      category_id: 5,
      tags: [{ id: 1, name: "existing" }],
      isPrivateMessage: false,
      details: {
        can_edit: true,
        notification_level: 1,
        updateNotifications: async () => {
          throw failure;
        },
      },
    };
    const category = {
      id: 5,
      name: "Support",
      slug: "support",
      notification_level: 1,
      setNotification: async () => {
        throw failure;
      },
    };
    const tagContextExtras = {
      routeName: "tag.show",
      tag: { name: "bugs", slug: "bugs", id: 9 },
      router: {
        urlFor: (...args) =>
          this.owner.lookup("service:router").urlFor(...args),
        currentRoute: {
          attributes: {
            tagNotification: {
              notification_level: 1,
              update: async () => {
                throw failure;
              },
            },
          },
        },
      },
    };

    const baseContext = buildContext(this.owner);
    const itemsWithoutTagPerm = getSyncItems({
      query: "",
      context: { ...baseContext, topic },
    });
    assert.false(
      itemsWithoutTagPerm.some((item) => item.id === "topic:add-tag"),
      "hides topic:add-tag when site.can_tag_topics is false"
    );

    site.set("can_tag_topics", true);
    const topicContext = { ...baseContext, topic };
    const topicItems = getSyncItems({ query: "", context: topicContext });
    assert.true(
      topicItems.some((item) => item.id === "topic:add-tag"),
      "shows topic:add-tag when site.can_tag_topics is true"
    );

    const addTagItem = topicItems.find((item) => item.id === "topic:add-tag");
    await getSubMenuItems(addTagItem, { query: "bug", context: topicContext });
    const selectedTagIds =
      tagSearchParams["selected_tag_ids[]"] || tagSearchParams.selected_tag_ids;
    const selectedTags =
      tagSearchParams["selected_tags[]"] || tagSearchParams.selected_tags;
    assert.deepEqual(
      selectedTagIds,
      ["1"],
      "sends selected_tag_ids for tag objects"
    );
    assert.strictEqual(
      selectedTags,
      undefined,
      "does not send deprecated selected_tags when tags have ids"
    );

    const searchInTopicItem = topicItems.find(
      (item) => item.id === "topic:search-in-topic"
    );
    const searchResults = await getSubMenuItems(searchInTopicItem, {
      query: "hit",
      context: topicContext,
    });
    assert.strictEqual(
      searchResults[0]?.label,
      i18n("command_center.actions.post_number_by_user", {
        number: 4,
        username: "bob",
      }),
      "labels in-topic search hits with post number and author instead of repeating topic title"
    );

    const updateStub = sinon.stub(Topic, "update").resolves({});
    const alertStub = sinon.stub(dialog, "alert");
    const saveStub = sinon.stub(currentUser, "save").rejects(failure);
    const clearStub = sinon.stub(userStatus, "clear").rejects(failure);

    try {
      const moveItem = topicItems.find(
        (item) => item.id === "topic:move-to-category"
      );
      const moveChildren = await getSubMenuItems(moveItem, {
        query: "",
        context: topicContext,
      });
      const currentCategoryOption = moveChildren.find(
        (item) => item.id === "topic:move-category:5"
      );
      await currentCategoryOption.perform();
      assert.true(
        updateStub.notCalled,
        "does not call Topic.update when selecting the topic's current category"
      );

      const togglePresence = getSyncItems({
        query: "presence",
        context: topicContext,
      }).find((item) => item.id === "action:toggle-presence");
      await togglePresence.perform();
      assert.false(
        currentUser.user_option.hide_presence,
        "rolls back hide_presence when save fails"
      );
      assert.strictEqual(
        alertStub.callCount,
        1,
        "surfaces error when toggle-presence fails"
      );

      const topicNotify = topicItems.find(
        (item) => item.id === "topic:notifications"
      );
      await topicNotify.children[0].perform();
      assert.strictEqual(
        alertStub.callCount,
        2,
        "catches and surfaces topic notification failure"
      );

      const categoryItems = getSyncItems({
        query: "",
        context: { ...baseContext, category },
      });
      const categoryNotify = categoryItems.find(
        (item) => item.id === "category:notifications:5"
      );
      await categoryNotify.children[0].perform();
      assert.strictEqual(
        alertStub.callCount,
        3,
        "catches and surfaces category notification failure"
      );

      const tagItems = getSyncItems({
        query: "",
        context: { ...baseContext, ...tagContextExtras },
      });
      const tagNotify = tagItems.find(
        (item) => item.id === "tag:notifications:bugs"
      );
      await tagNotify.children[0].perform();
      assert.strictEqual(
        alertStub.callCount,
        4,
        "catches and surfaces tag notification failure"
      );

      const clearStatus = getSyncItems({
        query: "clear status",
        context: topicContext,
      }).find((item) => item.id === "action:clear-status");
      await clearStatus.perform();
      assert.strictEqual(
        alertStub.callCount,
        5,
        "catches and surfaces clear-status failure"
      );
    } finally {
      updateStub.restore();
      alertStub.restore();
      saveStub.restore();
      clearStub.restore();
    }
  });
});
