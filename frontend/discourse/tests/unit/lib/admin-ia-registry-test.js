import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import {
  findAdminIaItem,
  findAdminIaPage,
  findAdminIaSection,
  listedAdminIaSections,
  shortcutPath,
  tabSettings,
  visibleAdminIaSections,
} from "discourse/admin/lib/admin-ia-registry";
import {
  resetAdminIaRouter,
  setAdminIaRouter,
} from "discourse/admin/lib/admin-ia-routes";
import { canOpenAdminPage } from "discourse/lib/admin-ia-moderation";
import { resetAdminFeatures } from "discourse/lib/admin-ia-plugin-features";
import {
  allToggleChanges,
  allToggleSettings,
  toggleSettingFor,
} from "discourse/lib/admin-ia-sections";
import PreloadStore from "discourse/lib/preload-store";
import { activeSectionId } from "discourse/lib/sidebar/admin-active-page";
import { newNavigationSections } from "discourse/lib/sidebar/admin-new-navigation";
import {
  addAdminFeature,
  addAdminFeatureTab,
} from "discourse/tests/helpers/admin-ia-helpers";
import { logIn } from "discourse/tests/helpers/qunit-helpers";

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

import { i18n } from "discourse-i18n";

module("Unit | Lib | admin IA registry", function (hooks) {
  hooks.afterEach(() => {
    resetAdminFeatures();
    resetAdminIaRouter();
  });

  test("core tabs take their settings from site_settings.yml placements", function (assert) {
    PreloadStore.store("adminTabSettings", {
      "logo/logo": { common: ["logo"], form: ["favicon"] },
    });

    const item = findAdminIaItem("branding", "logo");
    assert.deepEqual(tabSettings(item, item.tabs[0]), {
      common: ["logo"],
      form: ["favicon"],
    });
    assert.deepEqual(tabSettings(item, { id: "nothing-here" }), {});
  });

  test("a feature whose tabs leave settings out gets an Advanced tab, last", function (assert) {
    PreloadStore.store("adminTabSettings", {
      "logo/logo": { common: ["logo"], advanced: ["x"] },
      "logo/mobile": { advanced: ["y"], legacy: ["old"] },
      "rate-limits/settings": { common: ["unique_posts_mins"] },
    });

    const item = findAdminIaItem("branding", "logo");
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
      "about-your-site/organization": { common: ["company_name"] },
      "about-your-site/legal": { common: ["tos_url"], advanced: ["a"] },
      "about-your-site/site-admin": {
        common: ["global_notice"],
        advanced: ["b"],
        legacy: ["old"],
      },
    });

    const item = findAdminIaItem("site", "about-your-site");
    const [community, organization, legal, siteAdmin, advanced] = item.tabs;
    assert.deepEqual(tabSettings(item, community), {
      common: ["title"],
      form: ["extra"],
    });
    assert.deepEqual(tabSettings(item, organization), {
      common: ["company_name"],
    });
    assert.deepEqual(tabSettings(item, legal), { common: ["tos_url"] });
    assert.deepEqual(tabSettings(item, siteAdmin), {
      common: ["global_notice"],
    });
    assert.true(advanced.advanced);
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
    assert.false(item.tabs[1].hasSettings);
    assert.strictEqual(
      activeSectionId({ name: "adminPlugins.show.poll-reports" }),
      "spaces"
    );
  });

  // Where plugins' features go is AdminFeatureData's (admin_feature_data_spec.rb).
  test("a plugin feature names its toggle", function (assert) {
    addAdminFeature({
      ...polls("writing"),
      item: { ...polls().item, toggleSetting: "poll_enabled" },
    });

    assert.strictEqual(toggleSettingFor("polls"), "poll_enabled");
    assert.true(allToggleSettings().includes("poll_enabled"), "loaded too");
  });

  test("a feature that is an upcoming change is switched by it", function (assert) {
    addAdminFeature({
      ...polls("writing"),
      item: { ...polls().item, upcomingChange: "poll_enabled" },
    });

    assert.strictEqual(toggleSettingFor("polls"), "poll_enabled");
    assert.deepEqual(allToggleChanges(), ["poll_enabled"]);
    assert.false(allToggleSettings().includes("poll_enabled"));
  });

  test("a plugin tab joins an existing item", function (assert) {
    addAdminFeatureTab({
      section: "writing",
      item: "composer",
      after: "formatting",
      tab: {
        id: "spoilers",
        name: "Spoilers",
        settings: { common: ["spoiler_enabled"], advanced: ["x"] },
        route: "adminPlugins.show.spoilers",
      },
    });

    const item = findAdminIaItem("writing", "composer");
    const tab =
      item.tabs[item.tabs.findIndex(({ id }) => id === "formatting") + 1];
    assert.strictEqual(tab.id, "spoilers");
    assert.deepEqual(tabSettings(item, tab), { common: ["spoiler_enabled"] });
    assert.deepEqual(tabSettings(item, item.tabs.at(-1)).common, ["x"]);
    assert.strictEqual(
      activeSectionId({ name: "adminPlugins.show.spoilers" }),
      "writing"
    );
  });

  test("Advanced comes last, wherever a plugin puts it; an Overview stays where it is placed", function (assert) {
    addAdminFeature({
      ...polls(),
      tabs: [
        { id: "advanced", name: "Advanced", advanced: true },
        ...polls().tabs,
      ],
    });
    addAdminFeatureTab({
      section: "spaces",
      item: "polls",
      after: "settings",
      tab: { id: "overview", overview: true },
    });

    assert.deepEqual(
      findAdminIaItem("spaces", "polls").tabs.map((tab) => tab.id),
      ["settings", "overview", "reports", "advanced"]
    );
  });

  test("a plugin tab joins another plugin's feature", function (assert) {
    addAdminFeature(polls());
    addAdminFeatureTab({
      section: "spaces",
      item: "polls",
      tab: { id: "quizzes", name: "Quizzes" },
    });

    assert.deepEqual(
      findAdminIaItem("spaces", "polls").tabs.map((tab) => tab.id),
      ["settings", "reports", "quizzes"]
    );
  });

  // Placing them (chains, `before`) is the server's: AdminFeatureData.
  test("features plugins declare take their settings and tabs", function (assert) {
    const feature = (id, after) => ({
      section: "community",
      after,
      item: { id, icon: "comment" },
      tabs: [{ id: "settings" }],
    });
    PreloadStore.store("adminTabSettings", {
      "a/settings": { advanced: ["x"] },
    });
    addAdminFeature(feature("a", "categories"));
    addAdminFeature(feature("b", "a"));
    addAdminFeatureTab({
      section: "social-logins",
      item: "discord-login",
      tab: { id: "apple" },
    });

    const ids = findAdminIaSection("community").items.map((i) => i.id);
    assert.deepEqual(ids.slice(0, 3), ["categories", "a", "b"], "in order");
    const a = findAdminIaItem("community", "a");
    assert.true(a.tabs[0].hasSettings, "placed in its settings.yml");
    assert.deepEqual(tabSettings(a, a.tabs.at(-1)), { common: ["x"] });
    assert.false(findAdminIaItem("community", "b").tabs[0].hasSettings);
    assert.strictEqual(
      findAdminIaItem("social-logins", "discord-login").tabs.at(-1).id,
      "apple"
    );
    assert.true(allToggleSettings().includes("enable_badges"));

    PreloadStore.remove("adminTabSettings");
  });

  test("a core item whose tabs all come from plugins is hidden without them", function (assert) {
    assert.strictEqual(findAdminIaItem("site", "manage-account"), undefined);
  });

  test("a feature in an unknown section isn't listed", function (assert) {
    addAdminFeature(polls("nowhere"));

    assert.strictEqual(findAdminIaItem("nowhere", "polls"), undefined);
    assert.deepEqual(
      newNavigationSections({ router: {} }).map((s) => s.name),
      ["root", "customize", "manage"]
    );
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
    const tabs = () =>
      findAdminIaItem("advanced", "problem-checks", {
        moderator: true,
      }).tabs.map((tab) => tab.id);

    assert.deepEqual(tabs(), ["problems"], "not without a summary for them");

    PreloadStore.store("adminFeatures", {
      features: [],
      tabs: [],
      moderatorOverviews: ["problem-checks"],
    });
    resetAdminFeatures();

    assert.deepEqual(tabs(), ["problems", "overview"]);
    PreloadStore.remove("adminFeatures");
  });

  test("Moderation points at every feature moderators can use elsewhere", function (assert) {
    addAdminFeature({
      section: "analytics",
      item: { id: "insights", icon: "eye" },
      tabs: [{ id: "overview", route: "adminReports", moderator: true }],
    });
    const moderator = { admin: false, moderator: true };
    const shortcuts = findAdminIaSection("moderation", moderator)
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
    assert.false(
      findAdminIaSection("moderation").items.some((item) => item.shortcut),
      "admins reach them from their own pages"
    );
    assert.true(
      findAdminIaSection("moderation", moderator).items.some(
        (item) => item.id === "logs-and-screening" && !item.shortcut
      ),
      "Logs & screening lives in Moderation"
    );
  });

  test("a shortcut to a feature its section's page leaves out names no section", function (assert) {
    const livesIn = Object.fromEntries(
      findAdminIaSection("moderation", { admin: false, moderator: true })
        .items.filter((item) => item.shortcut)
        .map((item) => [item.id, item.canonicalSectionName])
    );

    assert.strictEqual(livesIn.users, "Member experience");
    assert.strictEqual(
      livesIn.updates,
      undefined,
      "Updates has no card of its own"
    );
    assert.strictEqual(
      livesIn.dashboard,
      "Analytics",
      "Dashboard is a Favorite, not pinned"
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

  test("a group's page shows its section's features", function (assert) {
    const cards = (id, user) =>
      findAdminIaPage(id, user).items.map((card) => card.id);

    assert.deepEqual(cards("writing"), [
      "posting",
      "composer",
      "emoji-and-reactions",
      "uploads-and-previews",
    ]);
    assert.deepEqual(
      cards("moderation"),
      [
        "review",
        "logs-and-screening",
        "flags-and-moderation",
        "watched-words",
        "trust-levels",
        "spam",
      ],
      "only its own features (PM 420271 post 236)"
    );
    assert.true(
      ["user-defaults", "notifications"].every((id) =>
        cards("members").includes(id)
      ),
      "Members holds User defaults and Notifications"
    );
    assert.true(
      cards("analytics").includes("dashboard"),
      "Dashboard is Analytics' (a Favorite, not pinned)"
    );
    assert.deepEqual(
      cards("site"),
      [
        "about-your-site",
        "domain",
        "localization",
        "whats-new",
        "upcoming-changes",
      ],
      "two of Updates' tabs have a card there, not Updates itself"
    );
    assert.deepEqual(
      findAdminIaPage("site")
        .items.filter((item) => item.shortcut)
        .map((item) => [shortcutPath(item), item.canonicalSectionName]),
      [
        ["/admin/features/updates/what-s-new", undefined],
        ["/admin/features/updates/upcoming-changes", undefined],
      ],
      "without the section they're already in"
    );

    addAdminFeature({
      section: "monetization",
      item: { id: "ads", icon: "rectangle-ad" },
      tabs: [{ id: "settings", settings: ["ads_enabled"] }],
    });
    assert.deepEqual(cards("monetization"), ["ads"]);

    const moderator = { admin: false, moderator: true };
    assert.true(cards("moderation", moderator).includes("review"));
    assert.strictEqual(findAdminIaPage("writing", moderator), undefined);
  });

  test("tabs that all open the same page collapse", function (assert) {
    const tabIds = (section, item) =>
      findAdminIaItem(section, item).tabs.map((tab) => tab.id);

    assert.deepEqual(tabIds("analytics", "dashboard"), ["highlights"]);
    assert.deepEqual(
      tabIds("engagement", "badges"),
      ["badges", "settings"],
      "not when a tab has settings"
    );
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

  test("All features lists Updates, without its cards on Site details", function (assert) {
    const site = listedAdminIaSections({ admin: true }).find(
      (s) => s.id === "site"
    );
    const ids = site.items.map((item) => item.id);

    assert.true(ids.includes("updates"));
    assert.false(ids.includes("whats-new"));
    assert.false(ids.includes("upcoming-changes"));
  });

  test("canOpenAdminPage", function (assert) {
    const moderator = { admin: false, moderator: true };
    const opens = (url) => canOpenAdminPage(url, moderator);

    assert.true(opens("/admin/features/moderation"));
    assert.true(opens("/admin/features/users/all-users?list=new"));
    assert.true(opens("/admin/users/list/active"), "the server decides");
    assert.false(opens("/admin/features/appearance"));
    assert.false(opens("/admin/features/spam"), "admin-only feature");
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
          route: "adminReport",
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

  test("shortcuts to a feature or tab that isn't there are left out", function (assert) {
    const shortcut = (id, target) =>
      addAdminFeature({
        section: "ai",
        item: {
          id,
          icon: "link",
          shortcut: true,
          canonicalSection: "spaces",
          ...target,
        },
      });
    addAdminFeature(polls());
    shortcut("to-feature", { canonicalItem: "polls" });
    shortcut("to-tab", { canonicalItem: "polls", canonicalTab: "reports" });
    shortcut("to-missing-feature", { canonicalItem: "discord" });
    shortcut("to-missing-tab", { canonicalItem: "polls", canonicalTab: "ai" });

    assert.deepEqual(
      findAdminIaSection("ai").items.map((item) => item.id),
      ["to-feature", "to-tab"]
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

    test("Design wizard shows only where the wizard is offered", function (assert) {
      const tabIds = () =>
        findAdminIaItem("appearance", "setup-wizard").tabs.map((tab) => tab.id);
      const currentUser = logIn(this.owner);

      currentUser.set("can_run_design_wizard", false);
      assert.false(tabIds().includes("design-wizard"));

      currentUser.set("can_run_design_wizard", true);
      assert.true(tabIds().includes("design-wizard"));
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
