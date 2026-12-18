import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import {
  findAdminIaItem,
  findAdminIaSection,
  listedAdminIaSections,
  tabSettings,
  visibleAdminIaSections,
} from "discourse/admin/lib/admin-ia-registry";
import {
  resetAdminIaRouter,
  setAdminIaRouter,
} from "discourse/admin/lib/admin-ia-routes";
import {
  allToggleSettings,
  toggleSettingFor,
} from "discourse/admin/lib/admin-ia-toggles";
import { canOpenAdminPage } from "discourse/lib/admin-ia-moderation";
import {
  addAdminFeature,
  addAdminFeatureTab,
  resetAdminFeatures,
} from "discourse/lib/admin-ia-plugin-features";
import PreloadStore from "discourse/lib/preload-store";
import {
  activeSectionId,
  newNavigationSections,
  unplacedPluginLinks,
} from "discourse/lib/sidebar/admin-new-navigation";

const polls = (section = "talk-together") => ({
  section,
  item: { id: "polls", name: "Polls", icon: "chart-bar", plugin: "poll" },
  tabs: [
    { id: "settings", name: "Settings", settings: ["poll_enabled"] },
    {
      id: "reports",
      name: "Reports",
      route: "adminPlugins.show.poll-reports",
      routeModels: ["poll"],
    },
  ],
});

module("Unit | Lib | admin IA registry", function (hooks) {
  hooks.afterEach(() => {
    resetAdminFeatures();
    resetAdminIaRouter();
  });

  test("core tabs take their settings from site_settings.yml placements", function (assert) {
    PreloadStore.store("adminTabSettings", {
      "about-your-site/general": { common: ["title"], advanced: ["x"] },
    });

    const item = findAdminIaItem("your-site", "about-your-site");
    assert.deepEqual(tabSettings(item, item.tabs[0]), {
      common: ["title"],
      advanced: ["x"],
    });
    assert.deepEqual(tabSettings(item, { id: "nothing-here" }), {});
  });

  test("a plugin feature joins its section", function (assert) {
    addAdminFeature(polls());

    const item = findAdminIaItem("talk-together", "polls");
    assert.deepEqual(tabSettings(item, item.tabs[0]), {
      common: ["poll_enabled"],
    });
    assert.true(item.tabs[0].hasSettings);
    assert.false(item.tabs[1].hasSettings);
    assert.strictEqual(
      activeSectionId({ name: "adminPlugins.show.poll-reports" }),
      "talk-together"
    );
    assert.deepEqual(unplacedPluginLinks([{ routeModels: ["poll"] }]), []);
    assert.false(
      newNavigationSections({ router: {} }).some((s) => s.name === "other")
    );
  });

  test("a plugin feature can follow an item and name its toggle", function (assert) {
    addAdminFeature({
      ...polls("writing"),
      after: "composer",
      item: { ...polls().item, toggleSetting: "poll_enabled" },
    });

    const writing = visibleAdminIaSections({ admin: true }).find(
      (s) => s.id === "writing"
    );
    const ids = writing.items.map((i) => i.id);
    assert.strictEqual(ids[ids.indexOf("composer") + 1], "polls");
    assert.strictEqual(toggleSettingFor("polls"), "poll_enabled");
  });

  test("a plugin tab joins an existing item", function (assert) {
    addAdminFeatureTab({
      section: "writing",
      item: "composer",
      after: "formatting",
      tab: {
        id: "spoilers",
        name: "Spoilers",
        toggleSetting: "spoiler_enabled",
        settings: { common: ["spoiler_enabled"], advanced: ["x"] },
        route: "adminPlugins.show.spoilers",
      },
    });

    const item = findAdminIaItem("writing", "composer");
    const tab = item.tabs[1];
    assert.strictEqual(tab.id, "spoilers");
    assert.deepEqual(tabSettings(item, tab), {
      common: ["spoiler_enabled"],
      advanced: ["x"],
    });
    assert.strictEqual(
      toggleSettingFor("composer", "spoilers"),
      "spoiler_enabled"
    );
    assert.strictEqual(
      activeSectionId({ name: "adminPlugins.show.spoilers" }),
      "writing"
    );
  });

  test("features plugins declare in config/admin_features.yml are preloaded", function (assert) {
    const feature = (id, after) => ({
      section: "talk-together",
      after,
      item: { id, icon: "comment" },
      tabs: [{ id: "settings" }],
    });
    PreloadStore.store("adminTabSettings", {
      "a/settings": { advanced: ["x"] },
    });
    PreloadStore.store("adminFeatures", {
      features: [feature("b", "a"), feature("a", "discussion")],
      tabs: [
        {
          section: "login-and-security",
          item: "login-providers",
          tab: { id: "apple", toggleSetting: "apple_enabled" },
        },
      ],
    });

    const ids = findAdminIaSection("talk-together").items.map((i) => i.id);
    assert.deepEqual(ids.slice(0, 3), ["discussion", "a", "b"], "in order");
    const a = findAdminIaItem("talk-together", "a");
    assert.true(a.tabs[0].hasSettings, "placed in its settings.yml");
    assert.deepEqual(tabSettings(a, a.tabs[0]), { advanced: ["x"] });
    assert.false(findAdminIaItem("talk-together", "b").tabs[0].hasSettings);
    assert.deepEqual(
      findAdminIaItem("login-and-security", "login-providers").tabs.map(
        (t) => t.id
      ),
      ["apple"]
    );
    assert.strictEqual(
      toggleSettingFor("login-providers", "apple"),
      "apple_enabled"
    );
    assert.true(allToggleSettings().includes("apple_enabled"), "loaded too");
    assert.true(allToggleSettings().includes("enable_badges"));

    PreloadStore.remove("adminFeatures");
    PreloadStore.remove("adminTabSettings");
  });

  test("a core item whose tabs all come from plugins is hidden without them", function (assert) {
    assert.strictEqual(
      findAdminIaItem("login-and-security", "login-providers"),
      undefined
    );
  });

  test("a feature in an unknown section is listed under Other pages", function (assert) {
    addAdminFeature(polls("nowhere"));

    assert.strictEqual(findAdminIaItem("nowhere", "polls"), undefined);
    const sections = newNavigationSections({ router: {} });
    const [link] = sections.find((s) => s.name === "other").links;
    assert.strictEqual(link.name, "admin_ia_feature_polls");
    assert.strictEqual(link.route, "adminPlugins.show.poll-reports");
  });

  test("moderators see only the tabs, items and sections they can use", function (assert) {
    const moderator = { admin: false, moderator: true };
    const people = visibleAdminIaSections(moderator).find(
      (s) => s.id === "people"
    );

    assert.deepEqual(
      people.items.map((i) => [i.id, i.tabs.map((t) => t.id)]),
      [
        ["users", ["all-users"]],
        ["groups", ["all-groups"]],
      ]
    );
    assert.false(
      visibleAdminIaSections(moderator).some((s) => s.id === "appearance"),
      "no admin-only sections"
    );
    assert.strictEqual(
      visibleAdminIaSections({ admin: true }).length,
      visibleAdminIaSections({ admin: true, moderator: true }).length,
      "admins see everything"
    );
  });

  test("Moderation points at every feature moderators can use elsewhere", function (assert) {
    addAdminFeature({
      section: "analytics",
      item: { id: "insights", icon: "eye" },
      tabs: [{ id: "overview", route: "adminReports.index", moderator: true }],
    });
    const shortcuts = findAdminIaSection("moderation")
      .items.filter((item) => item.shortcut)
      .map((item) => [item.canonicalSection, item.id]);

    assert.deepEqual(shortcuts, [
      ["your-site", "updates"],
      ["people", "users"],
      ["people", "groups"],
      ["analytics", "dashboard"],
      ["analytics", "reports"],
      ["analytics", "insights"],
    ]);
    assert.true(
      findAdminIaSection("moderation").items.some(
        (item) => item.id === "logs-and-screening" && !item.shortcut
      ),
      "Logs & screening lives in Moderation"
    );
  });

  test("moderators reach their features through Moderation", function (assert) {
    const moderator = { admin: false, moderator: true };
    const [moderation] = listedAdminIaSections(moderator);

    assert.strictEqual(listedAdminIaSections(moderator).length, 1);
    assert.deepEqual(
      moderation.items.map((item) => item.id),
      [
        "review",
        "watched-words",
        "logs-and-screening",
        "updates",
        "users",
        "groups",
        "dashboard",
        "reports",
      ]
    );
    assert.true(
      findAdminIaItem("people", "users", moderator).tabs.length > 0,
      "shortcuts open the feature's home"
    );
  });

  test("tabs that all open the same page collapse", function (assert) {
    const tabIds = (section, item) =>
      findAdminIaItem(section, item).tabs.map((tab) => tab.id);

    assert.deepEqual(tabIds("analytics", "dashboard"), ["highlights"]);
    assert.deepEqual(tabIds("your-site", "setup-wizard"), ["setup-wizard"]);
    assert.deepEqual(
      tabIds("recognition", "badges"),
      ["badges", "settings"],
      "not when a tab has settings"
    );
  });

  // parity: logs.error-logs.link
  test("Error logs opens /logs", function (assert) {
    const tab = findAdminIaItem("developers", "developer").tabs.find(
      (t) => t.id === "error-logs"
    );

    assert.strictEqual(tab.href, "/logs");
  });

  test("All features leaves out sections without features", function (assert) {
    const ids = listedAdminIaSections({ admin: true }).map((s) => s.id);

    assert.false(ids.includes("collaborate"));
    addAdminFeature(polls("collaborate"));
    assert.true(
      listedAdminIaSections({ admin: true }).some((s) => s.id === "collaborate")
    );
  });

  test("canOpenAdminPage", function (assert) {
    const moderator = { admin: false, moderator: true };
    const opens = (url) => canOpenAdminPage(url, moderator);

    assert.true(opens("/admin/features/moderation"));
    assert.true(opens("/admin/features/people/users/all-users?list=new"));
    assert.true(opens("/admin/users/list/active"), "the server decides");
    assert.false(opens("/admin/features/appearance"));
    assert.false(
      opens("/admin/features/moderation/spam"),
      "admin-only feature"
    );
    assert.false(opens("/admin/recent-changes"));
    assert.true(canOpenAdminPage("/admin/recent-changes", { admin: true }));
  });

  test("plugin tabs marked `moderator` (admin_features.yml) reach Moderation", function (assert) {
    PreloadStore.store("adminFeatures", {
      features: [
        {
          section: "analytics",
          item: { id: "sentiment-analysis", icon: "face-smile-beam" },
          tabs: [
            { id: "settings" },
            {
              id: "report",
              route: "adminReports.show",
              routeModels: ["sentiment_analysis"],
              moderator: true,
            },
          ],
        },
      ],
    });
    const moderator = { admin: false, moderator: true };

    assert.true(
      findAdminIaSection("moderation", moderator).items.some(
        (item) => item.shortcut && item.canonicalItem === "sentiment-analysis"
      )
    );
    assert.deepEqual(
      findAdminIaItem("analytics", "sentiment-analysis", moderator).tabs.map(
        (tab) => tab.id
      ),
      ["report"]
    );
    PreloadStore.remove("adminFeatures");
  });

  test("plugin tabs whose route isn't loaded are left out", function (assert) {
    const feature = polls();
    feature.tabs[1].plugin = "poll";
    addAdminFeature(feature);
    setAdminIaRouter({
      urlFor(route) {
        if (route === "adminPlugins.show.poll-reports") {
          throw new Error(`There is no route named ${route}`);
        }
      },
    });

    const item = findAdminIaItem("talk-together", "polls");
    assert.deepEqual(
      item.tabs.map((tab) => tab.id),
      ["settings"]
    );
  });
});

module(
  "Unit | Lib | admin IA registry | setting-dependent tabs",
  function (hooks) {
    setupTest(hooks);

    // parity: form-templates.sidebar-link.disabled
    test("Form templates shows only while form templates are on", function (assert) {
      const tabIds = () =>
        findAdminIaItem("writing", "composer").tabs.map((tab) => tab.id);
      const siteSettings = this.owner.lookup("service:site-settings");

      siteSettings.enable_form_templates = false;
      assert.false(tabIds().includes("form-templates"));

      siteSettings.enable_form_templates = true;
      assert.true(tabIds().includes("form-templates"));
    });
  }
);
