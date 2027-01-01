import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import {
  opensElsewhere,
  showsInPlace,
} from "discourse/admin/lib/admin-ia-destination";
import { canOpenAdminPage } from "discourse/admin/lib/admin-ia-moderation";
import {
  adminIaNavSections,
  allToggleSettings,
  resetAdminFeatures,
  toggleSettingFor,
  unplacedFeatureLinks,
} from "discourse/admin/lib/admin-ia-plugin-features";
import {
  findAdminIaItem,
  findAdminIaPage,
  findAdminIaSection,
  listedAdminIaSections,
  tabSettings,
  visibleAdminIaSections,
} from "discourse/admin/lib/admin-ia-registry";
import {
  resetAdminIaRouter,
  setAdminIaRouter,
} from "discourse/admin/lib/admin-ia-routes";
import PreloadStore from "discourse/lib/preload-store";
import {
  addAdminFeature,
  addAdminFeatureTab,
} from "discourse/tests/helpers/admin-ia-helpers";
import { logIn } from "discourse/tests/helpers/qunit-helpers";
import { i18n } from "discourse-i18n";

const navSection = (id) => adminIaNavSections().find((s) => s.id === id);

const polls = (section = "spaces") => ({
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
      "branding/logo": { common: ["logo"], form: ["favicon"] },
    });

    const item = findAdminIaItem("appearance", "branding");
    assert.deepEqual(tabSettings(item, item.tabs[0]), {
      common: ["logo"],
      form: ["favicon"],
    });
    assert.deepEqual(tabSettings(item, { id: "nothing-here" }), {});
  });

  test("a feature whose tabs leave settings out gets an Advanced tab, last", function (assert) {
    PreloadStore.store("adminTabSettings", {
      "branding/logo": { common: ["logo"], advanced: ["x"] },
      "branding/fonts": { advanced: ["y"], legacy: ["old"] },
      "rate-limits/settings": { common: ["unique_posts_mins"] },
    });

    const item = findAdminIaItem("appearance", "branding");
    const advanced = item.tabs.at(-1);
    assert.strictEqual(advanced.id, "advanced");
    assert.strictEqual(
      advanced.name,
      i18n("admin.new_navigation.tab.advanced_name")
    );
    assert.strictEqual(advanced.moderator, undefined, "admins only");
    assert.deepEqual(tabSettings(item, item.tabs[0]), { common: ["logo"] });
    assert.deepEqual(tabSettings(item, advanced), {
      common: ["x", "y"],
      legacy: ["old"],
    });

    const rateLimits = findAdminIaItem("developers", "rate-limits");
    assert.false(
      rateLimits.tabs.some((tab) => tab.advanced),
      "none when every setting is on a tab"
    );
  });

  test("a feature's Advanced tab gets the settings its other tabs don't show", function (assert) {
    PreloadStore.store("adminTabSettings", {
      "about-your-site/community": { common: ["title"], form: ["extra"] },
      "about-your-site/legal": { common: ["tos_url"], advanced: ["a"] },
      "about-your-site/site-admin": {
        common: ["global_notice"],
        advanced: ["b"],
        legacy: ["old"],
      },
    });

    const item = findAdminIaItem("site", "about-your-site");
    const tab = (id) => item.tabs.find((t) => t.id === id);
    const advanced = item.tabs.at(-1);
    assert.deepEqual(tabSettings(item, tab("community")), {
      common: ["title"],
      form: ["extra"],
    });
    assert.deepEqual(tabSettings(item, tab("legal")), { common: ["tos_url"] });
    assert.deepEqual(tabSettings(item, tab("site-admin")), {
      common: ["global_notice"],
    });
    assert.strictEqual(advanced.id, "advanced", "last");
    assert.true(advanced.advanced);
    assert.true(advanced.hasSettings);
    assert.deepEqual(
      tabSettings(item, advanced),
      { common: ["a", "b"], legacy: ["old"] },
      "in tab order, legacy kept apart"
    );
  });

  test("a plugin feature joins its section", function (assert) {
    addAdminFeature(polls());

    const item = findAdminIaItem("spaces", "polls");
    assert.deepEqual(tabSettings(item, item.tabs[0]), {
      common: ["poll_enabled"],
    });
    assert.true(item.tabs[0].hasSettings);
    assert.strictEqual(item.tabs[1].hasSettings, undefined);
    assert.true(
      navSection("spaces").routes.includes("adminPlugins.show.poll-reports")
    );
    assert.true(navSection("spaces").plugins.includes("poll"));
    assert.deepEqual(unplacedFeatureLinks(), []);
  });

  test("a plugin feature can follow an item and name its toggle", function (assert) {
    addAdminFeature({
      ...polls("community"),
      after: "composer",
      item: { ...polls().item, toggleSetting: "poll_enabled" },
    });

    const community = visibleAdminIaSections({ admin: true }).find(
      (s) => s.id === "community"
    );
    const ids = community.items.map((i) => i.id);
    assert.strictEqual(ids[ids.indexOf("composer") + 1], "polls");
    assert.strictEqual(toggleSettingFor("polls"), "poll_enabled");
  });

  test("a plugin feature can lead its section", function (assert) {
    addAdminFeature({ ...polls("community"), before: "composer" });

    const ids = findAdminIaSection("community").items.map((i) => i.id);
    assert.deepEqual(ids.slice(0, 2), ["polls", "composer"]);
  });

  test("a plugin tab joins an existing item", function (assert) {
    addAdminFeatureTab({
      section: "community",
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

    const item = findAdminIaItem("community", "composer");
    const tab = item.tabs[1];
    assert.strictEqual(tab.id, "spoilers");
    assert.deepEqual(tabSettings(item, tab), { common: ["spoiler_enabled"] });
    assert.deepEqual(tabSettings(item, item.tabs.at(-1)).common, ["x"]);
    assert.strictEqual(
      toggleSettingFor("composer", "spoilers"),
      "spoiler_enabled"
    );
    assert.true(
      navSection("community").routes.includes("adminPlugins.show.spoilers")
    );
  });

  test("features plugins declare in config/admin_features.yml come placed", function (assert) {
    const feature = (id, after) => ({
      section: "spaces",
      after,
      item: { id, icon: "comment" },
      tabs: [{ id: "settings" }],
    });
    PreloadStore.store("adminTabSettings", {
      "a/settings": { advanced: ["x"] },
    });
    addAdminFeature(feature("a", "discussion"));
    addAdminFeature(feature("b", "a"));
    addAdminFeatureTab({
      section: "login-and-authentication",
      item: "social-login",
      tab: { id: "apple", toggleSetting: "apple_enabled" },
    });

    const ids = findAdminIaSection("spaces").items.map((i) => i.id);
    assert.deepEqual(ids.slice(0, 3), ["discussion", "a", "b"], "in order");
    const a = findAdminIaItem("spaces", "a");
    assert.true(a.tabs[0].hasSettings, "placed in its settings.yml");
    assert.deepEqual(tabSettings(a, a.tabs.at(-1)), { common: ["x"] });
    assert.strictEqual(
      findAdminIaItem("spaces", "b").tabs[0].hasSettings,
      undefined
    );
    assert.strictEqual(
      findAdminIaItem("login-and-authentication", "social-login").tabs.at(-1)
        .id,
      "apple"
    );
    assert.strictEqual(
      toggleSettingFor("social-login", "discord"),
      "enable_discord_logins",
      "core's login providers switch on with their enable setting"
    );
    assert.strictEqual(
      toggleSettingFor("single-sign-on", "discourseconnect"),
      "enable_discourse_connect"
    );
    assert.strictEqual(
      toggleSettingFor("social-login", "apple"),
      "apple_enabled"
    );
    assert.true(allToggleSettings().includes("apple_enabled"));

    PreloadStore.remove("adminTabSettings");
  });

  test("a core item whose tabs all come from plugins is hidden without them", function (assert) {
    assert.strictEqual(findAdminIaItem("site", "manage-account"), undefined);
  });

  test("a feature in an unknown section is listed under Other pages", function (assert) {
    addAdminFeature(polls("nowhere"));

    assert.strictEqual(findAdminIaItem("nowhere", "polls"), undefined);
    const [link] = unplacedFeatureLinks();
    assert.strictEqual(link.name, "admin_ia_feature_polls");
    assert.strictEqual(link.route, "adminPlugins.show.poll-reports");
  });

  test("moderators see only the tabs, items and sections they can use", function (assert) {
    const moderator = { admin: false, moderator: true };
    const members = visibleAdminIaSections(moderator).find(
      (s) => s.id === "members"
    );

    assert.deepEqual(
      members.items.map((i) => [i.id, i.tabs.map((t) => t.id)]),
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

  test("moderators see an Overview when the server says so", function (assert) {
    const overview = () =>
      findAdminIaItem("advanced", "problem-checks", { moderator: true })
        ?.tabs[0].id;

    assert.strictEqual(
      overview(),
      "problems",
      "not without a summary for them"
    );

    PreloadStore.store("adminFeatures", {
      moderatorOverviews: ["problem-checks"],
    });
    resetAdminFeatures();

    assert.strictEqual(overview(), "overview");
    PreloadStore.remove("adminFeatures");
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
      ["members", "users"],
      ["members", "groups"],
      ["site", "updates"],
      ["analytics", "dashboard"],
      ["analytics", "reports"],
      ["analytics", "insights"],
      ["advanced", "problem-checks"],
    ]);
    assert.true(
      findAdminIaSection("moderation").items.some(
        (item) => item.id === "logs-and-screening" && !item.shortcut
      ),
      "Logs & screening lives in Moderation"
    );
  });

  test("a shortcut to a feature its section's page leaves out names no section", function (assert) {
    const livesIn = Object.fromEntries(
      findAdminIaSection("moderation")
        .items.filter((item) => item.shortcut)
        .map((item) => [item.id, item.canonicalSectionName])
    );

    assert.strictEqual(livesIn.users, "Members");
    assert.strictEqual(livesIn.updates, undefined, "Home covers Updates");
    assert.strictEqual(livesIn.dashboard, undefined, "Dashboard is pinned");
  });

  test("moderators reach their features through Moderation", function (assert) {
    const moderator = { admin: false, moderator: true };
    const [moderation] = listedAdminIaSections(moderator);

    assert.strictEqual(listedAdminIaSections(moderator).length, 1);
    assert.deepEqual(
      moderation.items.map((item) => item.id),
      [
        "review",
        "logs-and-screening",
        "watched-words",
        "users",
        "groups",
        "updates",
        "dashboard",
        "reports",
        "problem-checks",
      ]
    );
    assert.true(
      findAdminIaItem("members", "users", moderator).tabs.length > 0,
      "shortcuts open the feature's home"
    );
  });

  test("a group's page shows its card sections and its features", function (assert) {
    const cards = (id, user) =>
      findAdminIaPage(id, user).items.map((card) =>
        card.sectionCard ? `[${card.id}]` : card.id
      );

    assert.deepEqual(cards("community"), [
      "[moderation]",
      "[login-and-authentication]",
      "[spaces]",
      "composer",
      "emoji-and-reactions",
      "uploads-and-previews",
    ]);
    assert.deepEqual(
      findAdminIaPage("community").items[0].features.map((f) => f.id),
      [
        "review",
        "logs-and-screening",
        "moderation",
        "watched-words",
        "trust-levels",
        "spam",
      ],
      "a section's card lists its features"
    );
    assert.false(cards("analytics").includes("dashboard"), "pinned");
    assert.false(cards("site").includes("updates"), "on Home");

    addAdminFeature({
      section: "monetization",
      item: { id: "ads", icon: "rectangle-ad" },
      tabs: [{ id: "settings", settings: ["ads_enabled"] }],
    });
    const site = cards("site");
    assert.strictEqual(site[site.indexOf("security") + 1], "[monetization]");

    const moderator = { admin: false, moderator: true };
    assert.deepEqual(cards("community", moderator), ["[moderation]"]);
    assert.deepEqual(
      findAdminIaPage("moderation").id,
      "moderation",
      "a card section's page is the section"
    );
  });

  test("a plugin feature whose tab is a link_card shows it in place", function (assert) {
    addAdminFeature({
      section: "developers",
      after: "debug",
      item: { id: "styleguide", icon: "book-open", plugin: "styleguide" },
      tabs: [
        {
          id: "styleguide",
          linkCard: {
            href: "/styleguide",
            description: "admin.styleguide.tab.description",
            label: "admin.styleguide.tab.open",
          },
        },
      ],
    });

    const ids = findAdminIaSection("developers").items.map((i) => i.id);
    assert.strictEqual(ids[ids.indexOf("debug") + 1], "styleguide");
    const item = findAdminIaItem("developers", "styleguide");
    assert.true(showsInPlace(item, item.tabs[0]), "its card, not a button");
    assert.false(opensElsewhere(item, item.tabs[0]));
  });

  test("tabs that all open the same page collapse", function (assert) {
    const tabIds = (section, item) =>
      findAdminIaItem(section, item).tabs.map((tab) => tab.id);

    assert.deepEqual(tabIds("analytics", "dashboard"), ["highlights"]);
    assert.deepEqual(
      tabIds("members", "badges"),
      ["badges", "settings"],
      "not when a tab has settings"
    );
  });

  test("Debug is one tab of cards for the tools outside the admin", function (assert) {
    const item = findAdminIaItem("developers", "debug");

    assert.deepEqual(
      item.tabs.map((tab) => tab.id),
      ["debug"]
    );
    assert.strictEqual(findAdminIaItem("developers", "developer"), undefined);
  });

  test("All features leaves out sections without features", function (assert) {
    const ids = listedAdminIaSections({ admin: true }).map((s) => s.id);

    assert.false(ids.includes("monetization"));
    addAdminFeature(polls("monetization"));
    assert.true(
      listedAdminIaSections({ admin: true }).some(
        (s) => s.id === "monetization"
      )
    );
  });

  test("canOpenAdminPage", function (assert) {
    const moderator = { admin: false, moderator: true };
    const opens = (url) => canOpenAdminPage(url, moderator);

    assert.true(opens("/admin/features/moderation"));
    assert.true(opens("/admin/features/members/users/all-users?list=new"));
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
    addAdminFeature({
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

    const item = findAdminIaItem("spaces", "polls");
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
        findAdminIaItem("community", "composer").tabs.map((tab) => tab.id);
      const siteSettings = this.owner.lookup("service:site-settings");

      siteSettings.enable_form_templates = false;
      assert.false(tabIds().includes("form-templates"));

      siteSettings.enable_form_templates = true;
      assert.true(tabIds().includes("form-templates"));
    });

    test("Design wizard shows only where the wizard is offered", function (assert) {
      const tabIds = () =>
        findAdminIaItem("appearance", "setup-wizard").tabs.map((tab) => tab.id);
      const currentUser = logIn(this.owner);
      currentUser.set("can_run_setup_wizard", false);

      currentUser.set("can_run_design_wizard", false);
      assert.strictEqual(
        findAdminIaItem("appearance", "setup-wizard"),
        undefined
      );

      currentUser.set("can_run_design_wizard", true);
      assert.deepEqual(tabIds(), ["design-wizard"]);

      currentUser.set("can_run_setup_wizard", true);
      assert.deepEqual(tabIds(), ["setup-wizard", "design-wizard"]);
    });

    test("Setup wizard shows only while the wizard is enabled", function (assert) {
      const item = () => findAdminIaItem("appearance", "setup-wizard");
      const currentUser = logIn(this.owner);
      currentUser.set("can_run_design_wizard", false);

      currentUser.set("can_run_setup_wizard", true);
      assert.deepEqual(
        item().tabs.map((tab) => tab.id),
        ["setup-wizard"]
      );

      currentUser.set("can_run_setup_wizard", false);
      assert.strictEqual(item(), undefined, "no tab left, so no tile");
    });
  }
);
