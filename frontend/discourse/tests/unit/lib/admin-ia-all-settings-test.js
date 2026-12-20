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
const titles = (groups) =>
  groups.map((g) => [g.name, g.siteSettings.map((s) => s.setting)]);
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

  test("groups settings by their feature, in IA order, homeless then Legacy last", function (assert) {
    const groups = groupAllSettings(settings);

    assert.deepEqual(titles(groups), [
      ["Branding", ["logo_small", "logo", "digest_logo"]],
      [
        i18n("admin.new_navigation.all_settings.no_other_home"),
        ["not_in_the_ia"],
      ],
      [
        i18n("admin.new_navigation.all_settings.legacy"),
        ["title_prettify", "allow_uppercase_posts"],
      ],
    ]);
    assert.deepEqual(
      groups.map((g) => g.section),
      ["Appearance", null, null]
    );
    assert.strictEqual(groups.at(-1).nameKey, "legacy");
  });

  test("shows a feature's tabs as subheadings, then Advanced; its legacy settings go to Legacy", function (assert) {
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

    const groups = groupAllSettings(about);
    assert.deepEqual(
      groups.map((g) => g.name),
      ["About your site", i18n("admin.new_navigation.all_settings.legacy")],
      "one section for the feature, then Legacy"
    );
    assert.deepEqual(subheadings(groups[0].siteSettings), [
      ["Community", ["title"]],
      ["Legal", ["tos_url"]],
      ["Site admin", ["global_notice"]],
      ["Advanced", ["svg_icon_subset"]],
    ]);
    assert.deepEqual(subheadings(groups[1].siteSettings), [
      ["About your site", ["old_about"]],
    ]);
  });

  test("a feature's section counts its tabs' form settings with the rest, not legacy", function (assert) {
    PreloadStore.store("adminTabSettings", {
      "about-your-site/community": { common: ["title"], form: ["extra"] },
      "about-your-site/site-admin": {
        advanced: ["svg_icon_subset"],
        legacy: ["old_about"],
      },
    });
    const [about, legacy] = groupAllSettings(
      ["title", "extra", "svg_icon_subset", "old_about"].map((name) =>
        setting(name)
      )
    );

    assert.deepEqual(
      about.siteSettings.map((s) => s.setting),
      ["title", "extra", "svg_icon_subset"]
    );
    assert.deepEqual(
      legacy.siteSettings.map((s) => s.setting),
      ["old_about"]
    );
  });

  test("a feature with one tab has no subheading; Legacy names its features", function (assert) {
    PreloadStore.store("adminTabSettings", {
      "rate-limits/settings": {
        common: ["unique_posts_mins"],
        legacy: ["old_rate_limit"],
      },
      "branding/logo": { legacy: ["old_logo"] },
    });
    const [rateLimits, legacy] = groupAllSettings(
      ["old_rate_limit", "unique_posts_mins", "old_logo"].map((name) =>
        setting(name)
      )
    );

    assert.deepEqual(subheadings(rateLimits.siteSettings), [
      [null, ["unique_posts_mins"]],
    ]);
    assert.deepEqual(
      subheadings(legacy.siteSettings),
      [
        ["Branding", ["old_logo"]],
        ["Rate limits", ["old_rate_limit"]],
      ],
      "in IA order"
    );
  });

  test("filters to one tab's settings, or a whole feature's", function (assert) {
    const tab = tabFilter("branding/logo");

    assert.strictEqual(tab.name, "Appearance › Branding › Logo");
    assert.strictEqual(tab.url, "/admin/features/appearance/branding/logo");
    assert.deepEqual(titles(groupAllSettings(settings, { names: tab.names })), [
      ["Branding", ["logo_small", "logo"]],
    ]);
    assert.strictEqual(
      groupAllSettings(settings, { names: tab.names })[0].nameKey,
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
