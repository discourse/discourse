import { module, test } from "qunit";
import {
  featurePage,
  featureSettingNames,
  featureShape,
  findAdminIaItem,
  landingTab,
  resolveFeatureTab,
  tabKind,
} from "discourse/admin/lib/admin-ia-registry";
import { resetAdminIaRouter } from "discourse/admin/lib/admin-ia-routes";
import {
  addAdminFeature,
  resetAdminFeatures,
} from "discourse/lib/admin-ia-plugin-features";
import PreloadStore from "discourse/lib/preload-store";

const ids = (list) => list.map(({ id }) => id);

module("Unit | Lib | admin IA shapes", function (hooks) {
  hooks.afterEach(() => {
    resetAdminFeatures();
    resetAdminIaRouter();
    PreloadStore.remove("adminFeatures");
    PreloadStore.remove("adminTabSettings");
  });

  test("a tab's kind follows from what it holds", function (assert) {
    const item = { id: "x" };

    assert.strictEqual(
      tabKind(item, { id: "settings", hasSettings: true }),
      "settings",
      "a slice of settings"
    );
    assert.strictEqual(
      tabKind(item, { id: "fonts", hasSettings: true, route: "adminFonts" }),
      "settings",
      "settings that also link to today's page"
    );
    assert.strictEqual(
      tabKind(
        { id: "about-your-site" },
        { id: "general", hasSettings: true, route: "adminConfig.about" }
      ),
      "editor",
      "a form that owns its settings"
    );
    assert.strictEqual(
      tabKind({ id: "badges" }, { id: "badges", route: "adminBadges" }),
      "list",
      "today's page, embedded"
    );
    assert.strictEqual(
      tabKind(item, { id: "reports", route: "adminReports" }),
      "list",
      "today's page, still on its own route"
    );
  });

  test("a tab can say its kind", function (assert) {
    const item = { id: "x" };

    assert.strictEqual(
      tabKind(item, { id: "robots", route: "adminRobots", kind: "editor" }),
      "editor"
    );
    assert.strictEqual(
      tabKind(item, { id: "words", hasSettings: true, kind: "list" }),
      "list"
    );
  });

  test("a feature's shape follows from its tabs", function (assert) {
    addAdminFeature({
      section: "collaborate",
      item: { id: "workflows", icon: "diagram-project", workspace: true },
      tabs: [
        { id: "workflows", route: "adminPlugins.show.workflows" },
        { id: "settings", settings: ["workflows_enabled"] },
      ],
    });
    const shape = (section, id) => featureShape(findAdminIaItem(section, id));

    assert.strictEqual(
      shape("appearance", "navigation"),
      "simple",
      "one settings tab"
    );
    assert.strictEqual(
      shape("organize-and-publish", "tracking-and-seo"),
      "area",
      "settings and editor tabs"
    );
    assert.strictEqual(shape("your-site", "about-your-site"), "area");
    assert.strictEqual(
      shape("organize-and-publish", "permalinks"),
      "tool",
      "a list tab"
    );
    assert.strictEqual(shape("your-site", "updates"), "tool");
    assert.strictEqual(
      shape("collaborate", "workflows"),
      "product",
      "marked as a workspace, whatever its tabs"
    );
  });

  test("a plugin feature from config/admin_features.yml gets its shape", function (assert) {
    const feature = (item, tabs) => ({
      section: "organize-and-publish",
      item: { icon: "check", ...item },
      tabs,
    });
    PreloadStore.store("adminTabSettings", {
      "solved/settings": { common: ["solved_enabled", "accept_all_solutions"] },
      "blog/settings": { common: ["blog_category"] },
    });
    PreloadStore.store("adminFeatures", {
      features: [
        feature({ id: "solved", toggleSetting: "solved_enabled" }, [
          { id: "settings" },
        ]),
        feature({ id: "blog" }, [
          { id: "blogs", route: "adminPlugins.show.blogs" },
          { id: "settings" },
        ]),
        feature({ id: "docs" }, [
          { id: "index", route: "adminPlugins.show.docs", kind: "editor" },
        ]),
        feature({ id: "workflows", workspace: true }, [
          { id: "workflows", route: "adminPlugins.show.workflows" },
        ]),
      ],
      tabs: [],
    });
    const item = (id) => findAdminIaItem("organize-and-publish", id);

    assert.strictEqual(featureShape(item("solved")), "simple");
    assert.deepEqual(
      featurePage(item("solved")).sections[0].rows,
      ["accept_all_solutions"],
      "the switch's setting is not a row"
    );
    assert.strictEqual(featureShape(item("blog")), "tool");
    assert.deepEqual(ids(featurePage(item("blog")).listTabs), ["blogs"]);
    assert.strictEqual(featurePage(item("blog")).settingsTab.id, "settings");
    assert.strictEqual(
      featureShape(item("docs")),
      "simple",
      "a tab that says it is an editor is a section"
    );
    assert.strictEqual(featureShape(item("workflows")), "product");
  });

  test("a settings area's tabs are its sections", function (assert) {
    PreloadStore.store("adminTabSettings", {
      "tracking-and-seo/analytics": {
        advanced: ["ga_advanced"],
        common: ["ga_code"],
        form: ["ga_form"],
        legacy: ["ga_old"],
      },
      "tracking-and-seo/search-engines": { common: ["allow_index"] },
      "tracking-and-seo/crawlers": { common: ["blocked_crawlers"] },
    });
    const item = findAdminIaItem("organize-and-publish", "tracking-and-seo");
    const { shape, listTabs, sections, settingsTab } = featurePage(item);

    assert.strictEqual(shape, "area");
    assert.deepEqual(listTabs, [], "no tabs");
    assert.strictEqual(settingsTab, null);
    assert.deepEqual(
      ids(sections),
      ["analytics", "search-engines", "crawlers", "robots-txt"],
      "in registry order, the robots.txt editor last"
    );
    assert.deepEqual(
      sections[0].rows,
      ["ga_code", "ga_advanced", "ga_form"],
      "common first, then advanced, legacy left out"
    );
    assert.strictEqual(sections[0].legacyCount, 1);
    assert.deepEqual(sections[3].rows, []);
    assert.true(Boolean(sections[3].form), "an editor brings its form");
  });

  test("a form that owns its settings keeps them out of the rows", function (assert) {
    PreloadStore.store("adminTabSettings", {
      "about-your-site/general": { form: ["title", "site_description"] },
    });
    const item = findAdminIaItem("your-site", "about-your-site");
    const [general] = featurePage(item).sections;

    assert.deepEqual(general.rows, []);
    assert.strictEqual(general.count, 2);
    assert.deepEqual(featureSettingNames(item), ["title", "site_description"]);
  });

  test("a tool has its lists first and Settings last", function (assert) {
    PreloadStore.store("adminTabSettings", {
      "permalinks/settings": { common: ["permalink_normalizations"] },
      "updates/experimental": { common: ["experimental_thing"] },
    });
    const permalinks = findAdminIaItem("organize-and-publish", "permalinks");
    const updates = findAdminIaItem("your-site", "updates");

    assert.deepEqual(ids(featurePage(permalinks).listTabs), ["permalinks"]);
    assert.strictEqual(featurePage(permalinks).settingsTab.id, "settings");
    assert.deepEqual(featurePage(permalinks).sections[0].rows, [
      "permalink_normalizations",
    ]);
    assert.strictEqual(landingTab(permalinks).id, "permalinks");

    assert.deepEqual(ids(featurePage(updates).listTabs), [
      "what-s-new",
      "upcoming-changes",
    ]);
    assert.deepEqual(
      ids(featurePage(updates).sections),
      ["experimental"],
      "a settings tab becomes a section of the Settings tab"
    );
  });

  test("a tool whose lists all open today's page opens on its settings", function (assert) {
    addAdminFeature({
      section: "talk-together",
      item: { id: "chat", icon: "comment", toggleSetting: "chat_enabled" },
      tabs: [
        { id: "settings", settings: ["chat_enabled", "chat_threads"] },
        { id: "webhooks", route: "adminPlugins.show.chat-webhooks" },
      ],
    });
    const item = findAdminIaItem("talk-together", "chat");
    const { listTabs, settingsTab } = featurePage(item);

    assert.deepEqual(ids(listTabs), ["webhooks"]);
    assert.strictEqual(settingsTab.id, "settings");
    assert.strictEqual(landingTab(item).id, "settings");
  });

  test("a switch's setting is counted, and is not a row", function (assert) {
    addAdminFeature({
      section: "talk-together",
      item: { id: "chat", icon: "comment", toggleSetting: "chat_enabled" },
      tabs: [
        {
          id: "settings",
          settings: {
            common: ["chat_enabled", "chat_threads"],
            advanced: ["chat_duration"],
            legacy: ["chat_old"],
          },
        },
        {
          id: "polls",
          toggleSetting: "poll_enabled",
          settings: ["poll_enabled", "poll_maximum_options"],
        },
      ],
    });
    const item = findAdminIaItem("talk-together", "chat");
    const [settings, polls] = featurePage(item).sections;

    assert.deepEqual(featureSettingNames(item), [
      "chat_enabled",
      "chat_threads",
      "chat_duration",
      "poll_enabled",
      "poll_maximum_options",
    ]);
    assert.deepEqual(settings.rows, ["chat_threads", "chat_duration"]);
    assert.deepEqual(polls.rows, ["poll_maximum_options"]);
    assert.strictEqual(
      polls.toggleSetting,
      "poll_enabled",
      "a tab's own switch goes to its section"
    );
  });

  test("old tab URLs lead to where the tab went", function (assert) {
    PreloadStore.store("adminTabSettings", {
      "tracking-and-seo/analytics": { common: ["ga_code"] },
      "tracking-and-seo/crawlers": { common: ["blocked_crawlers"] },
      "branding/logo": { common: ["logo"] },
      "branding/fonts": { common: ["base_font"] },
      "permalinks/settings": { common: ["permalink_normalizations"] },
    });
    const tracking = findAdminIaItem(
      "organize-and-publish",
      "tracking-and-seo"
    );
    const branding = findAdminIaItem("appearance", "branding");
    const permalinks = findAdminIaItem("organize-and-publish", "permalinks");
    const navigation = findAdminIaItem("appearance", "navigation");

    assert.deepEqual(
      resolveFeatureTab(tracking, "crawlers"),
      { anchor: "crawlers", tabId: null },
      "a section of the feature's page"
    );
    assert.deepEqual(
      resolveFeatureTab(branding, "fonts"),
      { anchor: "fonts", tabId: "settings" },
      "a section of a tool's Settings tab"
    );
    assert.deepEqual(
      resolveFeatureTab(tracking, "permalinks"),
      {
        moved: {
          section: "organize-and-publish",
          item: "permalinks",
          tab: "permalinks",
        },
      },
      "a tab that moved to another feature"
    );
    assert.strictEqual(
      resolveFeatureTab(permalinks, "permalinks").tab.id,
      "permalinks",
      "a list tab keeps its URL"
    );
    assert.deepEqual(
      ids(resolveFeatureTab(permalinks, "settings").sections),
      ["settings"],
      "a tool's Settings tab shows its sections"
    );
    assert.deepEqual(resolveFeatureTab(navigation, "nope"), {});
  });
});
