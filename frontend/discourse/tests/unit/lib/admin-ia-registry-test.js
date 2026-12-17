import { module, test } from "qunit";
import {
  findAdminIaItem,
  tabSettings,
  visibleAdminIaSections,
} from "discourse/admin/lib/admin-ia-registry";
import { toggleSettingFor } from "discourse/admin/lib/admin-ia-toggles";
import {
  addAdminFeature,
  addAdminFeatureTab,
  resetAdminFeatures,
} from "discourse/lib/admin-ia-plugin-features";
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
  hooks.afterEach(() => resetAdminFeatures());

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
});
