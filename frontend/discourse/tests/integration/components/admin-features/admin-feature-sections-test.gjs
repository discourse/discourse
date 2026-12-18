import { click, fillIn, findAll, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminFeatureSections from "discourse/admin/components/admin-feature-sections";
import {
  featurePage,
  findAdminIaItem,
} from "discourse/admin/lib/admin-ia-registry";
import {
  addAdminFeature,
  resetAdminFeatures,
} from "discourse/lib/admin-ia-plugin-features";
import { stubSiteSettings } from "discourse/tests/helpers/admin-ia-helpers";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import { i18n } from "discourse-i18n";

const SECTION = "talk-together";
const NAMES = [
  "apple",
  "banana",
  "cherry",
  "damson",
  "elderberry",
  "fig",
  "grape",
  "kiwi",
];

// A feature as a plugin declares it, read back from the registry.
function feature(item, tabs) {
  addAdminFeature({ section: SECTION, item: { icon: "gear", ...item }, tabs });
  return findAdminIaItem(SECTION, item.id);
}

const shownSettings = () =>
  findAll(".admin-feature-section__settings > .row.setting").map(
    (row) => row.dataset.setting
  );

module("Integration | Component | AdminFeatureSections", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.owner.lookup("service:current-user").set("admin", true);
    stubSiteSettings();
  });

  hooks.afterEach(() => resetAdminFeatures());

  test("shows every setting in place, common first, without the switch's own", async function (assert) {
    stubSiteSettings({ polls_enabled: { type: "bool", value: "true" } });
    const item = feature(
      { id: "polls", name: "Polls", toggleSetting: "polls_enabled" },
      [
        {
          id: "settings",
          name: "Settings",
          settings: {
            advanced: ["polls_rare"],
            common: ["polls_enabled", "polls_limit"],
            legacy: ["polls_old"],
          },
        },
      ]
    );
    const { sections } = featurePage(item);

    await render(
      <template>
        <AdminFeatureSections @item={{item}} @sections={{sections}} />
      </template>
    );

    assert.deepEqual(shownSettings(), ["polls_limit", "polls_rare"]);
    assert
      .dom(".admin-feature-section__header")
      .doesNotExist("a single section has no heading");
    assert.dom(".admin-feature-toc").doesNotExist();
    assert
      .dom(".admin-feature-filter")
      .doesNotExist("a short page has no filter, and its status bar counts");
    assert
      .dom(".admin-feature-sections__legacy")
      .hasText(i18n("admin.new_navigation.tab.legacy_hidden", { count: 1 }));
  });

  test("a feature without a switch says how many settings it has", async function (assert) {
    stubSiteSettings({ polls_limit: { value: "5", default: "3" } });
    const item = feature({ id: "polls", name: "Polls" }, [
      { id: "settings", name: "Settings", settings: ["polls_limit", "x"] },
    ]);
    const { sections } = featurePage(item);

    await render(
      <template>
        <AdminFeatureSections @item={{item}} @sections={{sections}} />
      </template>
    );

    assert
      .dom(".admin-feature-filter__summary")
      .hasText("2 settings · 1 changed");
    assert.dom(".admin-feature-filter__input").doesNotExist();
  });

  test("a long page can be filtered", async function (assert) {
    const item = feature({ id: "fruit", name: "Fruit" }, [
      { id: "settings", name: "Settings", settings: NAMES },
    ]);
    const { sections } = featurePage(item);

    await render(
      <template>
        <AdminFeatureSections @item={{item}} @sections={{sections}} />
      </template>
    );
    assert.deepEqual(shownSettings(), NAMES, "everything, before filtering");

    await fillIn(".admin-feature-filter__input", "cherry");
    assert.deepEqual(shownSettings(), ["cherry"]);
    assert.dom(".admin-feature-sections__empty").doesNotExist();

    await fillIn(".admin-feature-filter__input", "qqqq");
    assert.deepEqual(shownSettings(), []);
    assert
      .dom(".admin-feature-sections__empty")
      .hasText(i18n("admin.new_navigation.page.no_match", { filter: "qqqq" }));

    await fillIn(".admin-feature-filter__input", "");
    assert.deepEqual(shownSettings(), NAMES, "everything again");
  });

  test("Only show changed leaves the settings that differ from their default", async function (assert) {
    stubSiteSettings({
      banana: { value: "yellow", default: "green" },
      kiwi: { value: "1", default: "2" },
    });
    const item = feature({ id: "fruit", name: "Fruit" }, [
      { id: "settings", name: "Settings", settings: NAMES },
    ]);
    const { sections } = featurePage(item);

    await render(
      <template>
        <AdminFeatureSections @item={{item}} @sections={{sections}} />
      </template>
    );
    await click(".admin-feature-filter__changed input");

    assert.deepEqual(shownSettings(), ["banana", "kiwi"]);

    await fillIn(".admin-feature-filter__input", "kiwi");
    assert.deepEqual(shownSettings(), ["kiwi"], "together with the filter");
  });

  test("Only show changed says when nothing was changed", async function (assert) {
    const item = feature({ id: "fruit", name: "Fruit" }, [
      { id: "settings", name: "Settings", settings: NAMES },
    ]);
    const { sections } = featurePage(item);

    await render(
      <template>
        <AdminFeatureSections @item={{item}} @sections={{sections}} />
      </template>
    );
    await click(".admin-feature-filter__changed input");

    assert.deepEqual(shownSettings(), []);
    assert
      .dom(".admin-feature-sections__empty")
      .hasText(i18n("admin.new_navigation.page.none_changed"));
  });

  test("several sections get headings and a list of them", async function (assert) {
    const tabs = [
      {
        id: "sweet",
        name: "Sweet",
        description: "Ripe ones.",
        settings: NAMES.slice(0, 3),
      },
      { id: "sour", name: "Sour", settings: NAMES.slice(3, 4) },
      { id: "dried", name: "Dried", settings: NAMES.slice(4) },
    ];
    const area = feature({ id: "fruit", name: "Fruit" }, tabs);
    const pair = feature({ id: "pair", name: "Pair" }, tabs.slice(0, 2));
    const areaSections = featurePage(area).sections;
    const pairSections = featurePage(pair).sections;

    await render(
      <template>
        <AdminFeatureSections @item={{area}} @sections={{areaSections}} />
      </template>
    );

    assert.deepEqual(
      findAll(".admin-feature-section__title").map((el) => el.textContent),
      ["Sweet", "Sour", "Dried"]
    );
    assert
      .dom("[data-section-id='sweet'] .admin-feature-section__count")
      .hasText(i18n("admin.new_navigation.card.settings", { count: 3 }));
    assert
      .dom("[data-section-id='sweet'] .admin-feature-section__description")
      .hasText("Ripe ones.");
    assert.dom(".admin-feature-section#sour").exists("a section is an anchor");
    assert.deepEqual(
      findAll(".admin-feature-toc__link").map((a) => a.getAttribute("href")),
      ["#sweet", "#sour", "#dried"]
    );

    await fillIn(".admin-feature-filter__input", "damson");
    assert
      .dom(".admin-feature-section")
      .exists({ count: 1 }, "sections without a match go away");
    assert.dom(".admin-feature-toc__link").exists({ count: 1 });

    await render(
      <template>
        <AdminFeatureSections @item={{pair}} @sections={{pairSections}} />
      </template>
    );
    assert.dom(".admin-feature-section__title").exists({ count: 2 });
    assert
      .dom(".admin-feature-toc__link")
      .exists({ count: 2 }, "two sections are listed too");
  });

  test("a section's own switch sits in its heading", async function (assert) {
    stubSiteSettings({ gifs_enabled: { type: "bool", value: "false" } });
    const item = feature({ id: "emoji", name: "Emoji" }, [
      { id: "emoji", name: "Emoji", settings: ["emoji_set"] },
      {
        id: "gifs",
        name: "GIFs",
        toggleSetting: "gifs_enabled",
        settings: ["gifs_enabled", "gifs_provider"],
      },
    ]);
    const { sections } = featurePage(item);

    await render(
      <template>
        <AdminFeatureSections @item={{item}} @sections={{sections}} />
      </template>
    );

    assert
      .dom(
        "[data-section-id='gifs'] .admin-feature-section__header .admin-feature-toggle"
      )
      .hasAttribute("data-setting", "gifs_enabled");
    assert
      .dom("[data-section-id='emoji'] .admin-feature-toggle")
      .doesNotExist();
    assert.deepEqual(
      shownSettings(),
      ["emoji_set", "gifs_provider"],
      "and is not also a row"
    );
  });

  test("a section that also has a page of today links to it", async function (assert) {
    const item = feature({ id: "emoji", name: "Emoji" }, [
      {
        id: "emoji",
        name: "Emoji",
        settings: ["emoji_set"],
        href: "/admin/customize/emojis",
      },
    ]);
    const { sections } = featurePage(item);

    await render(
      <template>
        <AdminFeatureSections @item={{item}} @sections={{sections}} />
      </template>
    );

    assert
      .dom(".admin-feature-section__page")
      .hasText(i18n("admin.new_navigation.tab.manage", { name: "Emoji" }))
      .hasAttribute("href", "/admin/customize/emojis");
    assert.deepEqual(shownSettings(), ["emoji_set"]);
  });

  test("a section shows its purpose-built form", async function (assert) {
    const item = findAdminIaItem("talk-together", "discussion");
    const sections = featurePage(item).sections.filter(
      ({ id }) => id === "posting"
    );

    await render(
      <template>
        <AdminFeatureSections @item={{item}} @sections={{sections}} />
      </template>
    );

    assert.dom(".admin-feature-section__form .admin-heat-presets").exists();
  });
});
