import { render, triggerKeyEvent } from "@ember/test-helpers";
import { module, test } from "qunit";
import GroupsFormInteractionFields from "discourse/components/groups-form-interaction-fields";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import dSelect from "discourse/tests/helpers/d-select-helper";
import selectKit from "discourse/tests/helpers/select-kit-helper";
import { i18n } from "discourse-i18n";

module(
  "Integration | Component | GroupsFormInteractionFields",
  function (hooks) {
    setupRenderingTest(hooks);

    test("shows and updates the alias levels", async function (assert) {
      const model = { mentionable_level: 0, messageable_level: 99 };

      await render(
        <template><GroupsFormInteractionFields @model={{model}} /></template>
      );

      const mentionable = selectKit(".groups-form-mentionable-level");
      assert.strictEqual(mentionable.header().value(), "0");
      assert.strictEqual(
        mentionable.header().label(),
        i18n("groups.alias_levels.nobody"),
        "shows the lowest level"
      );

      await mentionable.expand();
      await mentionable.selectRowByValue(3);

      assert.strictEqual(model.mentionable_level, 3, "writes the picked level");
      assert.strictEqual(
        mentionable.header().value(),
        "3",
        "shows the picked level"
      );
      assert.strictEqual(
        selectKit(".groups-form-messageable-level").header().value(),
        "99"
      );
    });
  }
);

module(
  "Integration | Component | GroupsFormInteractionFields | with the new select controls",
  function (hooks) {
    setupRenderingTest(hooks);

    hooks.beforeEach(function () {
      this.siteSettings.enable_new_select_controls = true;
    });

    test("the alias levels are static selects named by their labels", async function (assert) {
      const model = { mentionable_level: 0, messageable_level: 99 };

      await render(
        <template><GroupsFormInteractionFields @model={{model}} /></template>
      );

      for (const [selector, key] of [
        [".groups-form-mentionable-level", "groups.alias_levels.mentionable"],
        [".groups-form-messageable-level", "groups.alias_levels.messageable"],
      ]) {
        assert.dom(selector).hasAttribute("role", "combobox");
        assert.dom(selector).doesNotHaveClass("--typeahead");
        const labelId = document
          .querySelector(selector)
          .getAttribute("aria-labelledby");
        assert.dom(`#${labelId}`).hasText(i18n(key));
      }
    });

    test("shows the held levels, writes picked ones and can't be emptied", async function (assert) {
      const model = { mentionable_level: null, messageable_level: 99 };

      await render(
        <template><GroupsFormInteractionFields @model={{model}} /></template>
      );

      assert
        .dSelect(".groups-form-mentionable-level")
        .hasValue(0, "an unset level shows the lowest");
      assert.dSelect(".groups-form-messageable-level").hasValue(99);

      await dSelect(".groups-form-mentionable-level").select(3);
      await dSelect(".groups-form-messageable-level").select(0);
      assert.strictEqual(model.mentionable_level, 3, "writes the number");
      assert.strictEqual(model.messageable_level, 0, "writes the number");

      await dSelect(".groups-form-mentionable-level").open();
      assert.dom("[role='option'].--none").doesNotExist("no option empties it");
      await dSelect(".groups-form-mentionable-level").close();

      await triggerKeyEvent(
        ".groups-form-mentionable-level",
        "keydown",
        "Backspace"
      );
      await triggerKeyEvent(
        ".groups-form-messageable-level",
        "keydown",
        "Delete"
      );
      assert.strictEqual(model.mentionable_level, 3, "keys keep it");
      assert.strictEqual(model.messageable_level, 0, "keys keep it");
    });
  }
);
