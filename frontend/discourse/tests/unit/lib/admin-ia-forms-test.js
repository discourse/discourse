import { module, test } from "qunit";
import { adminIaForm } from "discourse/admin/lib/admin-ia-forms";

module("Unit | Lib | admin IA forms", function () {
  test("Anniversaries › Cake day is a simple form", function (assert) {
    assert.true(
      adminIaForm({ id: "anniversaries" }, { id: "cake-day" }).simpleForm
    );
  });
});
