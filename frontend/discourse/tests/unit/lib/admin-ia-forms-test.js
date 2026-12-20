import { module, test } from "qunit";
import {
  ADMIN_IA_FORMS,
  adminIaForm,
} from "discourse/admin/lib/admin-ia-forms";
import { i18n } from "discourse-i18n";

const simpleForms = Object.entries(ADMIN_IA_FORMS).filter(
  ([, form]) => form.simpleForm
);

module("Unit | Lib | admin IA forms", function () {
  test("Anniversaries › Cake day is a simple form", function (assert) {
    assert.true(
      adminIaForm({ id: "anniversaries" }, { id: "cake-day" }).simpleForm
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
