import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import {
  pageForRoute,
  resetReportTitles,
} from "discourse/admin/lib/admin-ia-page";
import { addAdminFeature } from "discourse/tests/helpers/admin-ia-helpers";
import pretender, { response } from "discourse/tests/helpers/create-pretender";

const route = (name, params = {}, parent = null, attributes) => ({
  name,
  params,
  parent,
  attributes,
});
const item = route("adminFeatures.item", {
  section_id: "appearance",
  item_id: "branding",
});

module("Unit | Lib | admin IA page", function (hooks) {
  setupTest(hooks);
  hooks.beforeEach(() => resetReportTitles());

  const titleOf = async (...args) =>
    (await pageForRoute(route(...args)))?.title;

  test("names pages for history", async function (assert) {
    assert.deepEqual(
      await pageForRoute(
        route("adminFeatures.item.tab", { tab_id: "fonts" }, item)
      ),
      { title: "Branding › Fonts", icon: "palette" }
    );
    assert.deepEqual(
      await pageForRoute(
        route("adminFeatures.section", { section_id: "appearance" })
      ),
      { title: "Appearance", icon: "paintbrush" }
    );
    assert.strictEqual(
      await titleOf("adminBadges"),
      "Badges",
      "a tab named like its feature isn't repeated"
    );
    assert.strictEqual(
      await titleOf("adminEmojis.settings"),
      "Emoji & reactions › Emoji",
      "today's pages, by the tab that covers them"
    );
    assert.strictEqual(await titleOf("adminRecentChanges"), "Recent changes");
    assert.strictEqual(await titleOf("discovery.latest"), undefined);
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
  });

  test("a page without a name has its tab's", async function (assert) {
    assert.strictEqual(
      await titleOf("adminPermalinkNew"),
      "Tracking & SEO › Permalinks"
    );
  });

  test("a section's own overview says whose it is", async function (assert) {
    addAdminFeature({
      section: "ai",
      item: { id: "ai-overview", name: "Overview", icon: "toggle-on" },
      tabs: [{ id: "features", name: "Features", route: "aiFeatures" }],
    });

    for (const page of [
      route("adminFeatures.item", { section_id: "ai", item_id: "ai-overview" }),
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
