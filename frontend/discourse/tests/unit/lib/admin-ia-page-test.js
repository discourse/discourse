import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import {
  historyPageForRoute,
  historyPageTitles,
  pageForRoute,
  resetReportTitles,
} from "discourse/admin/lib/admin-ia-page";
import { adminIaSections } from "discourse/admin/lib/admin-ia-registry";
import PreloadStore from "discourse/lib/preload-store";
import { addAdminFeature } from "discourse/tests/helpers/admin-ia-helpers";
import pretender, { response } from "discourse/tests/helpers/create-pretender";

const route = (name, params = {}, parent = null, attributes) => ({
  name,
  params,
  parent,
  attributes,
});
const item = route("adminFeatures.item", { item_id: "logo" });

module("Unit | Lib | admin IA page", function (hooks) {
  setupTest(hooks);
  hooks.beforeEach(() => resetReportTitles());

  const titleOf = async (...args) =>
    (await pageForRoute(route(...args)))?.title;

  test("names pages for favorites", async function (assert) {
    assert.deepEqual(
      await pageForRoute(
        route("adminFeatures.item.tab", { tab_id: "mobile" }, item)
      ),
      { title: "Logo › Mobile", icon: "image" }
    );
    assert.strictEqual(
      (
        await pageForRoute(
          route("adminFeatures.item.tab", { tab_id: "logo" }, item)
        )
      )?.title,
      "Logo",
      "a tab named like its feature isn't repeated"
    );
    assert.deepEqual(
      await pageForRoute(
        route("adminFeatures.item", { item_id: "appearance" })
      ),
      { title: "Appearance", icon: "paintbrush" }
    );
    assert.strictEqual(
      (await pageForRoute(route("adminEmojis.settings")))?.title,
      "Emoji & reactions › Emoji",
      "today's pages, by the tab that covers them"
    );
    assert.strictEqual(
      (await pageForRoute(route("admin.backups.logs")))?.title,
      "Backups › Logs",
      "a tab's own page"
    );
    assert.strictEqual(
      await pageForRoute(route("discovery.latest")),
      undefined
    );
  });

  test("history and favorites use the registry for standalone pages and feature routes", async function (assert) {
    const sections = adminIaSections();
    const titles = historyPageTitles(sections);
    for (const [name, title, icon, key] of [
      ["admin.dashboard", "Home", "house", "home.title"],
      [
        "adminRecentChanges",
        "Recent changes",
        "list-check",
        "recent_changes.title",
      ],
      [
        "adminDashboard",
        "Dashboard",
        "gauge-high",
        "registry.tabs.dashboard.highlights.name",
      ],
      [
        "adminAllSettings",
        "All settings",
        "gears",
        "registry.tabs.all_settings.settings.name",
      ],
    ]) {
      const i18nKey = `admin.new_navigation.${key}`;
      assert.deepEqual(
        historyPageForRoute(route(name), sections),
        { icon, i18nKey },
        `${name} sends its registry key`
      );
      assert.strictEqual(
        titles.get(i18nKey)(),
        title,
        `${name} resolves its saved title`
      );
      assert.deepEqual(
        await pageForRoute(route(name)),
        { title, icon },
        `${name} has the same favorite label and icon`
      );
    }
    assert.deepEqual(
      await pageForRoute(route("adminHistory")),
      { title: "Recent activity", icon: "clock-rotate-left" },
      "History can still be a favorite"
    );
  });

  test("history stores the detail separately from its owning tab", async function (assert) {
    const page = historyPageForRoute(
      route("adminBadge", {}, null, { name: "Welcome" }),
      adminIaSections()
    );
    assert.strictEqual(
      page.i18nKey,
      "admin.new_navigation.registry.tabs.badges.badges.name",
      "the key contains no badge name"
    );
    assert.strictEqual(
      await page.dynamicTitle,
      "Welcome",
      "only the badge name goes in the dynamic title"
    );
  });

  test("names a page under a tab after what it shows", async function (assert) {
    pretender.get("/admin/reports", () =>
      response({ reports: [{ type: "signups", title: "Signups" }] })
    );
    const url = "https://me:pass@hooks.example.com/services/T0K3N?key=s3cret";

    for (const [name, model, title] of [
      ["adminBadge", { name: "Welcome" }, "Badges › Welcome"],
      ["adminReport", { type: "signups" }, "Reports › Signups"],
      ["adminReport", { type: "gone" }, "Reports"],
      ["adminApiKey", { description: "Deploys" }, "API keys › Deploys"],
      ["adminSiteTextEdit", { id: "js.reply" }, "Localization › js.reply"],
      ["adminWebHook", { payload_url: url }, "Webhooks › hooks.example.com"],
      ["adminPermalink", { url: "old/path" }, "Tracking & SEO › old/path"],
      [
        "adminEmbeddingHost",
        { host: "blog.example.com" },
        "Embed on your site › blog.example.com",
      ],
      [
        "adminMcpAccessEdit",
        { access_rule: { group_name: "staff" } },
        "MCP server › staff",
      ],
      ["adminMcpClient", { client: { name: "Editor" } }, "MCP server › Editor"],
    ]) {
      assert.strictEqual(await titleOf(name, {}, null, model), title);
    }

    PreloadStore.store("adminTabSettings", {
      "updates/experimental": { common: ["dsa_community_rules"] },
    });
    assert.strictEqual(
      await titleOf(
        "admin.schema",
        { setting_name: "dsa_community_rules" },
        null,
        { setting: { humanized_name: "DSA community rules" } }
      ),
      "Updates › DSA community rules"
    );

    const page = await pageForRoute({
      ...route("adminSearchLogs.term", {}, route("adminSearchLogs"), {
        title: "Search Count",
      }),
      queryParams: { term: "gardening" },
    });
    assert.strictEqual(page?.title, "Logs & screening › gardening");
  });

  test("a page without a name has its tab's", async function (assert) {
    assert.strictEqual(
      await titleOf("adminPermalinkNew"),
      "Tracking & SEO › Permalinks"
    );
  });

  test("a plugin's page isn't named after the plugin", async function (assert) {
    addAdminFeature({
      section: "community",
      item: { id: "gadgets", name: "Gadgets", icon: "gear" },
      tabs: [
        { id: "list", name: "List", route: "adminPlugins.show.gadgets" },
        { id: "logs", name: "Logs", route: "adminPlugins.show.gadget-logs" },
      ],
    });
    const model = { name: "gadgets-id" };
    const plugin = route("adminPlugins.show", {}, null, model);
    const list = route("adminPlugins.show.gadgets", {}, plugin, model);

    assert.strictEqual(
      await titleOf("adminPlugins.show.gadgets.new", {}, list),
      "Gadgets › List"
    );
    assert.strictEqual(
      await titleOf("adminPlugins.show.gadgets.edit", {}, list, {
        name: "gadget-1",
        display_name: "Gadget One",
      }),
      "Gadgets › Gadget One"
    );
  });

  test("a section's own overview says whose it is", async function (assert) {
    addAdminFeature({
      section: "ai",
      item: { id: "ai-overview", name: "Overview", icon: "toggle-on" },
      tabs: [{ id: "features", name: "Features", route: "aiFeatures" }],
    });

    for (const page of [
      route("adminFeatures.item", { item_id: "ai-overview" }),
      route("aiFeatures"),
    ]) {
      assert.strictEqual((await pageForRoute(page))?.title, "AI › Overview");
    }
  });

  test("a long name still fits what the server takes", async function (assert) {
    const title = await titleOf("adminPermalink", {}, null, {
      url: "a".repeat(1000),
    });

    assert.true(title.length <= 200);
  });
});
