import { tracked } from "@glimmer/tracking";
import { click, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import UserField from "discourse/components/user-field";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import dSelect from "discourse/tests/helpers/d-select-helper";
import selectKit from "discourse/tests/helpers/select-kit-helper";
import { i18n } from "discourse-i18n";

const SELECT = ".user-field.multiselect .d-select";

function buildField(attrs = {}) {
  return {
    id: 1,
    name: "Favorite seasons",
    description: "The ones you like best",
    field_type: "multiselect",
    options: ["Spring", "Summer", "Autumn"],
    required: false,
    ...attrs,
  };
}

module("Integration | Component | UserFields | Multiselect", function (hooks) {
  setupRenderingTest(hooks);

  test("writes the picked options' texts", async function (assert) {
    const field = buildField();
    const value = tracked(["Spring"]);

    await render(
      <template><UserField @field={{field}} @value={{value.value}} /></template>
    );
    const select = selectKit(".user-field.multiselect .multi-select");
    await select.expand();
    await select.selectRowByValue("Autumn");

    assert.deepEqual(value.value, ["Spring", "Autumn"]);
  });
});

module(
  "Integration | Component | UserFields | Multiselect | with the new select controls",
  function (hooks) {
    setupRenderingTest(hooks);

    hooks.beforeEach(function () {
      this.siteSettings.enable_new_select_controls = true;
    });

    test("lists the field's options and writes every held one's text", async function (assert) {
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
      assert.dSelect(SELECT).hasOptions(["Spring", "Summer", "Autumn"]);

      await dSelect(SELECT).select("Autumn");
      await dSelect(SELECT).select("Spring");
      assert.deepEqual(value.value, ["Autumn", "Spring"]);

      await dSelect(SELECT).removeTriggerChip("Autumn");
      assert.deepEqual(value.value, ["Spring"]);
    });

    test("is named by its label, which focuses it", async function (assert) {
      const field = buildField();

      await render(<template><UserField @field={{field}} /></template>);

      const [labelId] = document
        .querySelector(`${SELECT} [role='combobox']`)
        .getAttribute("aria-labelledby")
        .split(" ");
      assert.dom(`#${labelId}`).includesText("Favorite seasons");

      await click(".user-field.multiselect .control-label");
      assert.dom(`${SELECT} [role='combobox']`).isFocused();
    });

    test("shows a single stored answer, which the server sends as text", async function (assert) {
      const field = buildField();
      const value = tracked("Spring");

      await render(
        <template>
          <UserField @field={{field}} @value={{value.value}} />
        </template>
      );

      assert.dom(`${SELECT} .d-select__chip-label`).hasText("Spring");

      await dSelect(SELECT).select("Summer");
      assert.deepEqual(value.value, ["Spring", "Summer"]);
    });

    test("keeps an answer the field no longer offers", async function (assert) {
      const field = buildField();
      const value = tracked(["Monsoon"]);

      await render(
        <template>
          <UserField @field={{field}} @value={{value.value}} />
        </template>
      );

      assert.dom(`${SELECT} .d-select__chip-label`).hasText("Monsoon");

      await dSelect(SELECT).select("Summer");
      assert.deepEqual(value.value, ["Monsoon", "Summer"]);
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
    });
  }
);
