import { tracked } from "@glimmer/tracking";
import { click, render, triggerKeyEvent } from "@ember/test-helpers";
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

    test("lists the field's options and writes the picked one's text", async function (assert) {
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

      await dSelect(SELECT).open();
      assert.dSelect(SELECT).hasOptions(["Spring", "Autumn"]);
      assert
        .dom("[role='option'][data-value='Spring']")
        .hasText("Spring", "shows the option's text");

      await dSelect(SELECT).select("Autumn");
      assert.strictEqual(value.value, "Autumn");
      assert.dSelect(SELECT).hasValue("Autumn");
      assert.dSelect(SELECT).hasLabel("Autumn");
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

    test("an optional answer can be removed with a button", async function (assert) {
      const field = buildField();
      const value = tracked("Spring");

      await render(
        <template>
          <UserField @field={{field}} @value={{value.value}} />
        </template>
      );
      await dSelect(SELECT).clear();

      assert.strictEqual(value.value, null);
      assert.dSelect(SELECT).hasNoSelection();
    });

    test("a required answer offers no button to remove it", async function (assert) {
      const field = buildField({ required: true });

      await render(
        <template><UserField @field={{field}} @value="Spring" /></template>
      );

      assert.dSelect(SELECT).hasValue("Spring");
      assert.dom(`${SELECT} .d-select__clear`).doesNotExist();
    });

    test("keeps showing an answer the field no longer offers", async function (assert) {
      const field = buildField();

      await render(
        <template><UserField @field={{field}} @value="Monsoon" /></template>
      );

      assert.dSelect(SELECT).hasValue("Monsoon");
      assert.dSelect(SELECT).hasLabel("Monsoon");
    });

    test("a blank answer shows the prompt, as none held", async function (assert) {
      const field = buildField({ required: true });

      await render(
        <template><UserField @field={{field}} @value="" /></template>
      );

      assert.dSelect(SELECT).hasNoSelection();
      assert
        .dom(`${SELECT} .d-select__input`)
        .hasAttribute("placeholder", i18n("user_fields.none"));
      assert.dom(`${SELECT} .d-select__chip-label`).doesNotExist();
    });

    test("gives the form the element to focus", async function (assert) {
      const field = buildField();

      await render(<template><UserField @field={{field}} /></template>);

      assert.dom(field.element).hasAttribute("role", "combobox");
      field.element.focus();
      await triggerKeyEvent(field.element, "keydown", "ArrowDown");
      assert.dSelect(SELECT).isOpen();
    });
  }
);
