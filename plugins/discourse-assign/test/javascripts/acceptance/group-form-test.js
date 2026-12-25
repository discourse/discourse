import { click, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import selectKit from "discourse/tests/helpers/select-kit-helper";
import { i18n } from "discourse-i18n";

acceptance("Discourse Assign | Group form", function (needs) {
  needs.user();
  needs.settings({
    assign_enabled: true,
    enable_simplified_group_creation: true,
  });

  test("changing who can assign counts as an unsaved change", async function (assert) {
    await visit("/g/custom/new");
    await click(".group-form__advanced-toggle");
    await click(".group-form__nav-item[data-tab='access'] a");

    assert
      .dom(".d-floating-control-bar__label")
      .hasNoText("the form starts with no changes");

    const assignableLevel = selectKit(".groups-form-assignable-level");
    await assignableLevel.expand();
    await assignableLevel.selectRowByValue(99);

    assert
      .dom(".d-floating-control-bar__label")
      .hasText(i18n("groups.form.unsaved_changes"), "the change is tracked");
  });
});
