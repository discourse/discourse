import { findAll, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import { DSelect } from "discourse/tests/helpers/d-select-helper";
import DSelectLocale from "discourse/ui-kit/select/recipes/locales/d-select-locale";

/** The listed rows' values, in order. */
function listedValues() {
  return findAll("[role='option']").map((row) => row.dataset.value);
}

module(
  "Integration | ui-kit | select | recipes | DSelectLocale",
  function (hooks) {
    setupRenderingTest(hooks);

    hooks.beforeEach(function () {
      this.siteSettings.available_locales = [
        { value: "en", name: "English" },
        { value: "fr", name: "Français (French)" },
        { value: "pt_BR", name: "Português (Portuguese (Brazil))" },
      ];
    });

    test("lists the site's locales and shows the held one by name", async function (assert) {
      await render(<template><DSelectLocale @value="fr" /></template>);

      assert.dom("[role='combobox']").hasValue("Français (French)");

      await new DSelect().open();

      assert.deepEqual(listedValues(), ["en", "fr", "pt_BR"]);
    });

    test("lists only the locales a call site passes", async function (assert) {
      const locales = [
        { value: "en", name: "English" },
        { value: "pt_BR", name: "Português (Portuguese (Brazil))" },
      ];

      await render(<template><DSelectLocale @locales={{locales}} /></template>);
      await new DSelect().open();

      assert.deepEqual(listedValues(), ["en", "pt_BR"]);
    });

    test("emits the picked locale's code", async function (assert) {
      const emitted = [];
      const onChange = (value) => emitted.push(value);

      await render(
        <template>
          <DSelectLocale @onChange={{onChange}} @value="en" />
        </template>
      );
      await new DSelect().select("pt_BR");

      assert.deepEqual(emitted, ["pt_BR"]);
    });

    test("is named Language, or Languages when it holds several", async function (assert) {
      await render(<template><DSelectLocale /></template>);

      assert.dom("[role='combobox']").hasAttribute("aria-label", "Language");

      await render(<template><DSelectLocale @multiple={{true}} /></template>);

      assert.dom("[role='combobox']").hasAttribute("aria-label", "Languages");
    });
  }
);
