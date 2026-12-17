import { click, fillIn, findAll, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminFeatureHub from "discourse/admin/components/admin-feature-hub";
import { findAdminIaItem } from "discourse/admin/lib/admin-ia-registry";
import {
  addAdminFeature,
  resetAdminFeatures,
} from "discourse/lib/admin-ia-plugin-features";
import { stubSiteSettings } from "discourse/tests/helpers/admin-ia-helpers";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import { i18n } from "discourse-i18n";

const SECTION = "collaborate";

// Ids no bundled plugin uses, so no registry string describes them.
const FEATURES = [
  {
    item: { id: "hub-polls", name: "Polls", toggleSetting: "polls_enabled" },
    tabs: [
      {
        id: "settings",
        name: "Settings",
        settings: ["polls_enabled", "polls_limit", "polls_chart_colour"],
      },
    ],
  },
  {
    item: {
      id: "hub-events",
      name: "Events",
      toggleSetting: "events_enabled",
    },
    tabs: [
      {
        id: "settings",
        name: "Settings",
        settings: [
          "events_enabled",
          "calendar_first_day",
          "calendar_holidays",
          "calendar_timezone",
          "calendar_colour",
          "calendar_not_on_this_site",
        ],
      },
    ],
  },
  {
    item: {
      id: "hub-wiki",
      name: "Wiki",
      description: "Pages anyone can edit.",
    },
    tabs: [
      { id: "settings", name: "Settings", settings: ["wiki_edit_window"] },
    ],
  },
];

const shownFeatures = () =>
  findAll(".admin-feature-card").map((card) => card.dataset.featureId);

module("Integration | Component | AdminFeatureHub", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.owner.lookup("service:current-user").set("admin", true);
    this.requests = stubSiteSettings({
      polls_enabled: { type: "bool", value: "true" },
      events_enabled: { type: "bool", value: "false" },
      calendar_not_on_this_site: null,
    });
    FEATURES.forEach(({ item, tabs }) =>
      addAdminFeature({
        section: SECTION,
        item: { icon: "gear", ...item },
        tabs,
      })
    );
    this.section = {
      id: SECTION,
      items: FEATURES.map(({ item }) => findAdminIaItem(SECTION, item.id)),
    };
  });

  hooks.afterEach(() => resetAdminFeatures());

  test("says how many features and settings it filters, from one request", async function (assert) {
    const section = this.section;

    await render(<template><AdminFeatureHub @section={{section}} /></template>);

    assert
      .dom(".admin-feature-hub__filter")
      .hasAttribute(
        "placeholder",
        "Filter 3 features and 9 settings",
        "settings the site doesn't have aren't counted"
      );
    assert.deepEqual(shownFeatures(), ["hub-polls", "hub-events", "hub-wiki"]);
    assert
      .dom(".admin-feature-hub__count")
      .doesNotExist("nothing to count until the list is narrowed");
    assert.strictEqual(
      this.requests.filter((names) => names.includes("polls_limit")).length,
      1,
      "the features' settings come in one request"
    );
  });

  test("filters by name and description", async function (assert) {
    const section = this.section;
    await render(<template><AdminFeatureHub @section={{section}} /></template>);

    await fillIn(".admin-feature-hub__filter", "anyone can");

    assert.deepEqual(shownFeatures(), ["hub-wiki"]);
    assert
      .dom(".admin-feature-card__matches")
      .doesNotExist("a match by name or description lists no settings");
    assert
      .dom(".admin-feature-hub__count")
      .hasText(
        i18n("admin.new_navigation.hub.showing", { count: 3, shown: 1 })
      );
  });

  test("finds a feature by its settings and lists up to three of them", async function (assert) {
    const section = this.section;
    await render(<template><AdminFeatureHub @section={{section}} /></template>);

    await fillIn(".admin-feature-hub__filter", "calendar");

    assert.deepEqual(shownFeatures(), ["hub-events"]);
    assert.deepEqual(
      findAll(".admin-feature-card__match:not(.--more)").map((el) =>
        el.textContent.trim()
      ),
      ["calendar first day", "calendar holidays", "calendar timezone"]
    );
    assert
      .dom(".admin-feature-card__match.--more")
      .hasText(i18n("admin.new_navigation.card.more", { count: 1 }));

    await fillIn(".admin-feature-hub__filter", "colour");
    assert.deepEqual(shownFeatures(), ["hub-polls", "hub-events"]);

    await fillIn(".admin-feature-hub__filter", "qqqq");
    assert.deepEqual(shownFeatures(), []);
    assert
      .dom(".admin-features__empty")
      .hasText(i18n("admin.new_navigation.features.no_results"));
  });

  test("shows the features that are on or off", async function (assert) {
    const section = this.section;
    await render(<template><AdminFeatureHub @section={{section}} /></template>);

    await click(".admin-feature-hub__status input[value='off']");
    assert.deepEqual(shownFeatures(), ["hub-events"]);

    await click(".admin-feature-hub__status input[value='on']");
    assert.deepEqual(
      shownFeatures(),
      ["hub-polls", "hub-wiki"],
      "a feature without a switch counts as on"
    );

    await click(".admin-feature-hub__status input[value='all']");
    assert.deepEqual(shownFeatures(), ["hub-polls", "hub-events", "hub-wiki"]);
  });

  test("moderators filter features without the on or off control", async function (assert) {
    this.owner
      .lookup("service:current-user")
      .setProperties({ admin: false, moderator: true });
    const section = this.section;

    await render(<template><AdminFeatureHub @section={{section}} /></template>);

    assert.dom(".admin-feature-hub__status").doesNotExist();
    assert
      .dom(".admin-feature-hub__filter")
      .hasAttribute(
        "placeholder",
        "Filter 3 features",
        "they can't read site settings"
      );
    assert.deepEqual(this.requests, [], "and none are asked for");

    await fillIn(".admin-feature-hub__filter", "calendar");
    assert.deepEqual(shownFeatures(), [], "nor matched");
  });
});
