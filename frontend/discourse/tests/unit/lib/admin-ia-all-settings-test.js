import { module, test } from "qunit";
import {
  groupAllSettings,
  settingSubheadings,
  tabFilter,
} from "discourse/admin/lib/admin-ia-all-settings";
import { setAdminIaRouter } from "discourse/admin/lib/admin-ia-routes";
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
const subheadings = (siteSettings) => titles(settingSubheadings(siteSettings));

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
  });

  test("a feature's tabs are its subheadings, in the page's order; Legacy's are the features", function (assert) {
    PreloadStore.store("adminTabSettings", {
      "branding/fonts": { common: ["base_font"], legacy: ["old_font"] },
      "branding/logo": {
        form: ["logo_small"],
        common: ["logo"],
        advanced: ["digest_logo"],
      },
      "discussion/posting": { legacy: ["title_prettify"] },
    });
    const [branding, legacy] = groupAllSettings(
      [
        "title_prettify",
        "old_font",
        "digest_logo",
        "base_font",
        "logo",
        "logo_small",
      ].map((name) => setting(name))
    );

    assert.deepEqual(subheadings(branding.siteSettings), [
      ["Logo", ["logo", "logo_small"]],
      ["Fonts", ["base_font"]],
      ["Advanced", ["digest_logo"]],
    ]);
    assert.deepEqual(subheadings(legacy.siteSettings), [
      ["Branding", ["old_font"]],
      ["Discussion", ["title_prettify"]],
    ]);
  });

  test("settings keep their feature while its tab's page isn't loaded", function (assert) {
    PreloadStore.store("adminTabSettings", {
      "localization/site-texts": { common: ["a_text_setting"] },
    });
    setAdminIaRouter({
      urlFor() {
        throw new Error("There is no such route");
      },
    });
    const [group] = groupAllSettings([setting("a_text_setting")]);

    assert.strictEqual(group.name, "Localization");
    assert.deepEqual(subheadings(group.siteSettings), [
      ["Site texts", ["a_text_setting"]],
    ]);
  });

  test("settings without a feature have no subheading", function (assert) {
    assert.deepEqual(subheadings([setting("not_in_the_ia")]), [
      [null, ["not_in_the_ia"]],
    ]);
  });

  test("filters to one tab's settings", function (assert) {
    const tab = tabFilter("branding/logo");

    assert.strictEqual(tab.name, "Appearance › Branding › Logo");
    assert.strictEqual(tab.url, "/admin/features/appearance/branding/logo");
    assert.deepEqual(titles(groupAllSettings(settings, { names: tab.names })), [
      ["Branding", ["logo_small", "logo"]],
    ]);
    assert.deepEqual(
      titles(
        groupAllSettings(settings, {
          names: tabFilter("branding/advanced").names,
        })
      ),
      [["Branding", ["digest_logo"]]],
      "the settings Logo leaves out are on Branding's Advanced tab"
    );
    assert.strictEqual(tabFilter("branding/nope"), undefined);
  });
});
