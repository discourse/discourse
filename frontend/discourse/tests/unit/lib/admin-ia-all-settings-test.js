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

  test("groups settings by their tab, in IA order, homeless last", function (assert) {
    assert.deepEqual(titles(groupAllSettings(settings)), [
      ["Branding › Logo", ["logo_small", "logo"]],
      ["Branding › Advanced", ["digest_logo"]],
      ["Discussion › Posting", ["allow_uppercase_posts"]],
      [
        i18n("admin.new_navigation.all_settings.no_other_home"),
        ["not_in_the_ia"],
      ],
    ]);
    assert.deepEqual(
      groupAllSettings(settings).groups.map((g) => g.section),
      ["Appearance", "Appearance", "Spaces", null]
    );
  });

  test("leaves unchanged legacy settings out unless asked for", function (assert) {
    assert.strictEqual(groupAllSettings(settings).hiddenLegacy, 1);

    const result = groupAllSettings(settings, { includeLegacy: true });
    assert.strictEqual(result.hiddenLegacy, 0);
    assert.deepEqual(titles(result)[2], [
      "Discussion › Posting",
      ["title_prettify", "allow_uppercase_posts"],
    ]);
  });

  test("filters to one tab's settings", function (assert) {
    const tab = tabFilter("branding/logo");

    assert.strictEqual(tab.name, "Appearance › Branding › Logo");
    assert.strictEqual(tab.url, "/admin/features/appearance/branding/logo");
    assert.deepEqual(titles(groupAllSettings(settings, { names: tab.names })), [
      ["Branding › Logo", ["logo_small", "logo"]],
    ]);
    assert.deepEqual(
      titles(
        groupAllSettings(settings, {
          names: tabFilter("branding/advanced").names,
        })
      ),
      [["Branding › Advanced", ["digest_logo"]]],
      "the settings Logo leaves out are on Branding's Advanced tab"
    );
    assert.strictEqual(
      groupAllSettings(settings, { names: tab.names }).groups[0].nameKey,
      "branding/logo",
      "keyed like the tab param"
    );
    assert.strictEqual(tabFilter("branding/nope"), undefined);
  });
});
