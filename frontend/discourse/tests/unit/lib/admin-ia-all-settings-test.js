import { module, test } from "qunit";
import {
  groupAllSettings,
  settingSubheadings,
  tabFilter,
} from "discourse/admin/lib/admin-ia-all-settings";
import PreloadStore from "discourse/lib/preload-store";
import { setupTabSettings } from "discourse/tests/helpers/admin-ia-helpers";
import { i18n } from "discourse-i18n";

const setting = (name, value = "", def = "") => ({
  setting: name,
  value,
  default: def,
});
const titles = (result) =>
  result.groups.map((g) => [g.name, g.siteSettings.map((s) => s.setting)]);
const subheadings = (siteSettings) =>
  settingSubheadings(siteSettings).map((s) => [
    s.name,
    s.siteSettings.map((x) => x.setting),
  ]);

const settings = [
  setting("logo_small"),
  setting("logo"),
  setting("digest_logo"),
  setting("title_prettify", "true", "true"),
  setting("allow_uppercase_posts", "true", "false"),
  setting("not_in_the_ia"),
];

module("Unit | Lib | admin IA all settings", function (hooks) {
  setupTabSettings(hooks);

  test("groups settings by their feature, in IA order, homeless last", function (assert) {
    assert.deepEqual(titles(groupAllSettings(settings)), [
      ["Branding", ["logo_small", "logo", "digest_logo"]],
      ["Discussion", ["allow_uppercase_posts"]],
      [
        i18n("admin.new_navigation.all_settings.no_other_home"),
        ["not_in_the_ia"],
      ],
    ]);
    assert.deepEqual(
      groupAllSettings(settings).groups.map((g) => g.section),
      ["Appearance", "Spaces", null]
    );
  });

  test("leaves unchanged legacy settings out unless asked for", function (assert) {
    assert.strictEqual(groupAllSettings(settings).hiddenLegacy, 1);

    const result = groupAllSettings(settings, { includeLegacy: true });
    assert.strictEqual(result.hiddenLegacy, 0);
    assert.deepEqual(titles(result)[1], [
      "Discussion",
      ["title_prettify", "allow_uppercase_posts"],
    ]);
  });

  test("shows a feature's tabs as subheadings, then Advanced, then Legacy", function (assert) {
    PreloadStore.store("adminTabSettings", {
      "about-your-site/community": { common: ["title"] },
      "about-your-site/legal": { common: ["tos_url"] },
      "about-your-site/site-admin": {
        common: ["global_notice"],
        advanced: ["svg_icon_subset"],
        legacy: ["old_about"],
      },
    });
    const about = [
      "old_about",
      "svg_icon_subset",
      "global_notice",
      "tos_url",
      "title",
    ].map((name) => setting(name));

    const { groups } = groupAllSettings(about, { includeLegacy: true });
    assert.deepEqual(
      groups.map((g) => g.name),
      ["About your site"],
      "one section for the feature"
    );
    assert.deepEqual(subheadings(groups[0].siteSettings), [
      ["Community", ["title"]],
      ["Legal", ["tos_url"]],
      ["Site admin", ["global_notice"]],
      ["Advanced", ["svg_icon_subset"]],
      [i18n("admin.new_navigation.all_settings.legacy"), ["old_about"]],
    ]);
    assert.deepEqual(
      subheadings(about.slice(1)).map(([name]) => name),
      ["Community", "Legal", "Site admin", "Advanced"],
      "no Legacy subheading without legacy settings"
    );
  });

  test("a feature with one tab has no subheading but Legacy", function (assert) {
    PreloadStore.store("adminTabSettings", {
      "rate-limits/settings": {
        common: ["unique_posts_mins"],
        legacy: ["old_rate_limit"],
      },
    });

    assert.deepEqual(
      subheadings([setting("old_rate_limit"), setting("unique_posts_mins")]),
      [
        [null, ["unique_posts_mins"]],
        [i18n("admin.new_navigation.all_settings.legacy"), ["old_rate_limit"]],
      ]
    );
  });

  test("filters to one tab's settings, or a whole feature's", function (assert) {
    const tab = tabFilter("branding/logo");

    assert.strictEqual(tab.name, "Appearance › Branding › Logo");
    assert.strictEqual(tab.url, "/admin/features/appearance/branding/logo");
    assert.deepEqual(titles(groupAllSettings(settings, { names: tab.names })), [
      ["Branding", ["logo_small", "logo", "digest_logo"]],
    ]);
    assert.strictEqual(
      groupAllSettings(settings, { names: tab.names }).groups[0].nameKey,
      "branding",
      "keyed by the feature"
    );
    assert.strictEqual(tabFilter("branding/nope"), undefined);

    const feature = tabFilter("branding");
    assert.strictEqual(feature.name, "Appearance › Branding");
    assert.strictEqual(feature.tab.id, "logo", "back to its first tab");
    assert.strictEqual(tabFilter("about-your-site").tab.id, "community");
    assert.deepEqual([...feature.names], ["logo_small", "logo", "digest_logo"]);
  });
});
