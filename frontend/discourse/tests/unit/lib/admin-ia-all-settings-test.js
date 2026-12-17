import { module, test } from "qunit";
import {
  groupAllSettings,
  tabFilter,
} from "discourse/admin/lib/admin-ia-all-settings";
import { setupTabSettings } from "discourse/tests/helpers/admin-ia-helpers";
import { i18n } from "discourse-i18n";

const setting = (name, value = "", def = "") => ({
  setting: name,
  value,
  default: def,
});
const titles = (result) =>
  result.groups.map((g) => [g.name, g.siteSettings.map((s) => s.setting)]);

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

  test("groups settings by their home, in IA order, homeless last", function (assert) {
    assert.deepEqual(titles(groupAllSettings(settings)), [
      ["Appearance › Branding › Logo", ["logo_small", "logo", "digest_logo"]],
      ["Talk together › Discussion › Posting", ["allow_uppercase_posts"]],
      [
        i18n("admin.new_navigation.all_settings.no_other_home"),
        ["not_in_the_ia"],
      ],
    ]);
  });

  test("hides unchanged legacy settings unless the Legacy level is picked", function (assert) {
    assert.strictEqual(groupAllSettings(settings).hiddenLegacy, 1);
    assert.deepEqual(titles(groupAllSettings(settings, "legacy")), [
      [
        "Talk together › Discussion › Posting",
        ["title_prettify", "allow_uppercase_posts"],
      ],
    ]);
  });

  test("filters by level", function (assert) {
    assert.deepEqual(titles(groupAllSettings(settings, "common")), [
      ["Appearance › Branding › Logo", ["logo_small", "logo"]],
    ]);
  });

  test("filters to one tab's settings", function (assert) {
    const tab = tabFilter("branding/logo");

    assert.strictEqual(tab.name, "Appearance › Branding › Logo");
    assert.strictEqual(tab.url, "/admin/features/appearance/branding/logo");
    assert.deepEqual(titles(groupAllSettings(settings, "all", tab.names)), [
      ["Appearance › Branding › Logo", ["logo_small", "logo", "digest_logo"]],
    ]);
    assert.strictEqual(tabFilter("branding/nope"), undefined);
  });
});
