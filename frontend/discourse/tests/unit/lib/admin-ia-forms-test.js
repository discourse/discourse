import { module, test } from "qunit";
import {
  ADMIN_IA_FORMS,
  showsSimpleForm,
} from "discourse/admin/lib/admin-ia-forms";
import { i18n } from "discourse-i18n";

const simpleForms = Object.entries(ADMIN_IA_FORMS).filter(
  ([, form]) => form.simpleForm
);

module("Unit | Lib | admin IA forms", function () {
  test("a tab's settings are a simple form unless its form says otherwise", function (assert) {
    const tab = (item, id, extra) => [{ id: item }, { id, ...extra }];

    assert.true(
      showsSimpleForm(...tab("polls", "settings")),
      "the default, e.g. a plugin's tab"
    );
    assert.true(showsSimpleForm(...tab("anniversaries", "cake-day")));
    assert.true(
      showsSimpleForm(...tab("about-your-site", "legal")),
      "grouped in cards"
    );
    assert.false(
      showsSimpleForm(...tab("polls", "advanced", { advanced: true })),
      "the Advanced tab is the dense list"
    );
    assert.true(
      showsSimpleForm(...tab("emoji-and-reactions", "emoji")),
      "under a page of its own, e.g. the custom emoji list"
    );
    assert.false(
      showsSimpleForm(...tab("review", "settings")),
      "a purpose-built form that saves on its own keeps the list under it"
    );
  });

  test("a setting is grouped on one simple form only", function (assert) {
    const homes = {};
    for (const [key, form] of simpleForms) {
      for (const name of form.groups.flatMap((g) => g.settings ?? [])) {
        (homes[name] ??= new Set()).add(key);
      }
    }
    const twice = Object.entries(homes)
      .filter(([, keys]) => keys.size > 1)
      .map(([name, keys]) => `${name}: ${[...keys].join(", ")}`);

    assert.deepEqual(twice, []);
  });

  test("every simple-form card has a heading string", function (assert) {
    const missing = simpleForms.flatMap(([key, form]) =>
      form.groups
        .filter((g) => i18n(g.heading).startsWith("[en."))
        .map((g) => `${key}: ${g.heading}`)
    );

    assert.deepEqual(missing, []);
  });
});
