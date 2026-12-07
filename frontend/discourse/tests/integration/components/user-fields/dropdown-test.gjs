import { tracked } from "@glimmer/tracking";
import { click, render, settled, triggerKeyEvent } from "@ember/test-helpers";
import { module, test } from "qunit";
import UserField from "discourse/components/user-field";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import dSelect from "discourse/tests/helpers/d-select-helper";
import selectKit from "discourse/tests/helpers/select-kit-helper";
import { i18n } from "discourse-i18n";

const SELECT = ".user-field.dropdown .d-select";

function buildField(attrs = {}) {
  return {
    id: 1,
    name: "Favorite season",
    description: "The one you like best",
    field_type: "dropdown",
    options: ["Spring", "Autumn"],
    required: false,
    ...attrs,
  };
}

module("Integration | Component | UserFields | Dropdown", function (hooks) {
  setupRenderingTest(hooks);

  test("writes the picked option's text", async function (assert) {
    const field = buildField();
    const value = tracked(null);

    await render(
      <template><UserField @field={{field}} @value={{value.value}} /></template>
    );
    const select = selectKit(".user-field.dropdown .combo-box");
    await select.expand();
    await select.selectRowByValue("Autumn");

    assert.strictEqual(value.value, "Autumn");
  });
});

module(
  "Integration | Component | UserFields | Dropdown | with the new select controls",
  function (hooks) {
    setupRenderingTest(hooks);

    hooks.beforeEach(function () {
      this.siteSettings.enable_new_select_controls = true;
    });

    test("is named by its label, which focuses it", async function (assert) {
      const field = buildField();

      await render(<template><UserField @field={{field}} /></template>);

      const labelId = document
        .querySelector(`${SELECT} [role='combobox']`)
        .getAttribute("aria-labelledby");
      assert.dom(`#${labelId}`).includesText("Favorite season");

      await click(".user-field.dropdown .control-label");
      assert.dom(`${SELECT} [role='combobox']`).isFocused();
    });

    test("gives the form the element to focus, lists the options and writes the picked one's text", async function (assert) {
      const field = buildField();
      const value = tracked(null);

      await render(
        <template>
          <UserField @field={{field}} @value={{value.value}} />
        </template>
      );

      assert.dSelect(SELECT).hasNoSelection();
      assert
        .dom(`${SELECT} .d-select__input`)
        .hasAttribute("placeholder", i18n("user_fields.none"));

      // The form focuses this element; ArrowDown on it opens the list.
      assert.dom(field.element).hasAttribute("role", "combobox");
      field.element.focus();
      await triggerKeyEvent(field.element, "keydown", "ArrowDown");
      assert.dSelect(SELECT).isOpen();

      assert.dSelect(SELECT).hasOptions(["Spring", "Autumn"]);
      assert
        .dom("[role='option'][data-value='Spring']")
        .hasText("Spring", "shows the option's text");

      await dSelect(SELECT).select("Autumn");
      assert.strictEqual(value.value, "Autumn");
      assert.dSelect(SELECT).hasValue("Autumn");
      assert.dSelect(SELECT).hasLabel("Autumn");
    });

    test("an optional answer keeps showing one the field no longer offers, and can be removed", async function (assert) {
      const field = buildField();
      const value = tracked("Monsoon");

      await render(
        <template>
          <UserField @field={{field}} @value={{value.value}} />
        </template>
      );

      assert.dSelect(SELECT).hasValue("Monsoon");
      assert.dSelect(SELECT).hasLabel("Monsoon");

      value.value = "Spring";
      await settled();
      await dSelect(SELECT).clear();

      assert.strictEqual(value.value, null);
      assert.dSelect(SELECT).hasNoSelection();
    });

    test("a required answer shows the prompt when blank, and offers no button to remove it", async function (assert) {
      const field = buildField({ required: true });
      const value = tracked("");

      await render(
        <template>
          <UserField @field={{field}} @value={{value.value}} />
        </template>
      );

      assert.dSelect(SELECT).hasNoSelection();
      assert
        .dom(`${SELECT} .d-select__input`)
        .hasAttribute("placeholder", i18n("user_fields.none"));
      assert.dom(`${SELECT} .d-select__chip-label`).doesNotExist();

      value.value = "Spring";
      await settled();

      assert.dSelect(SELECT).hasValue("Spring");
      assert.dom(`${SELECT} .d-select__clear`).doesNotExist();
    });
  }
);
