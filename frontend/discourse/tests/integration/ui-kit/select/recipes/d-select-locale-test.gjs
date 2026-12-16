import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import DSelectLocale from "discourse/ui-kit/select/recipes/locales/d-select-locale";

/** A locale as the site settings service lists it. */
function locale(value, nativeName, localizedName = nativeName) {
  return {
    value,
    name:
      localizedName === nativeName
        ? nativeName
        : `${localizedName} (${nativeName})`,
    native_name: nativeName,
    localized_name: localizedName,
  };
}

const ENGLISH = locale("en", "English");
const FRENCH = locale("fr", "Français", "French");
const PORTUGUESE_BR = locale("pt_BR", "Português (Brasil)", "Portuguese");

module(
  "Integration | ui-kit | select | recipes | DSelectLocale",
  function (hooks) {
    setupRenderingTest(hooks);

    hooks.beforeEach(function () {
      this.siteSettings.available_locales = [ENGLISH, FRENCH, PORTUGUESE_BR];
    });

    test("lists the site's locales by name, each with its own name below", async function (assert) {
      await render(<template><DSelectLocale @value="fr" /></template>);

      const select = dSelect();
      assert
        .dSelect(select)
        .hasLabel("French", "the held locale shows by its interface name");

      await select.open();

      assert.dSelect(select).hasOptions(["en", "fr", "pt_BR"]);
      assert.strictEqual(
        select.option("pt_BR").name,
        "Portuguese",
        "named in the interface"
      );
      assert
        .dom(".d-select-locale__native", select.optionElement("pt_BR"))
        .hasText("Português (Brasil)", "its own name below");
      assert
        .dom(".d-select-locale__native", select.optionElement("en"))
        .doesNotExist("a locale named the same in both has one name");
    });

    test("marks only each locale's own name with its language", async function (assert) {
      await render(<template><DSelectLocale @noneOption={{true}} /></template>);
      await dSelect().open();

      assert
        .dom("[lang]", dSelect().optionElement("pt_BR"))
        .hasAttribute("lang", "pt-BR")
        .hasText("Português (Brasil)", "the interface name isn't marked");
      assert
        .dom("[lang]", dSelect().optionElement("fr"))
        .hasAttribute("lang", "fr")
        .hasText("Français");
      assert
        .dom("[lang]", dSelect().optionElement(""))
        .doesNotExist("the none option isn't a language");
    });

    test("shows held chips by their interface name, unmarked", async function (assert) {
      await render(
        <template>
          <DSelectLocale @multiple={{true}} @value={{array "fr" "pt_BR"}} />
        </template>
      );

      const select = dSelect();
      assert.dom(select.chipElement("fr")).includesText("French");
      assert.dom(select.chipElement("pt_BR")).includesText("Portuguese");
      for (const chip of select.chips()) {
        assert.dom("[lang]", select.chipElement(chip.value)).doesNotExist();
      }
    });

    test("finds a locale by either name, ignoring accents", async function (assert) {
      await render(<template><DSelectLocale /></template>);
      const select = dSelect();

      await select.search("francais");
      assert.dSelect(select).hasOptions(["fr"], "by its own name, unaccented");

      await select.search("portuguese");
      assert
        .dSelect(select)
        .hasOptions(["pt_BR"], "by its name in the interface language");
    });

    test("holds an empty locale as no locale", async function (assert) {
      await render(
        <template>
          <DSelectLocale
            @noneOption={{true}}
            @texts={{hash noneLabel="(default)"}}
            @value=""
          />
        </template>
      );

      assert
        .dSelect()
        .hasLabel("(default)", "shows the none option, not an unknown locale");
    });

    test("lists only the locales a call site passes", async function (assert) {
      const locales = [ENGLISH, PORTUGUESE_BR];

      await render(<template><DSelectLocale @locales={{locales}} /></template>);
      await dSelect().open();

      assert.dSelect().hasOptions(["en", "pt_BR"]);
    });

    test("emits the picked locale's code", async function (assert) {
      const emitted = [];
      const onChange = (value) => emitted.push(value);

      await render(
        <template>
          <DSelectLocale @onChange={{onChange}} @value="en" />
        </template>
      );
      await dSelect().select("pt_BR");

      assert.deepEqual(emitted, ["pt_BR"]);
    });

    test("draws a call site's icon on its trigger", async function (assert) {
      await render(
        <template>
          <DSelectLocale @icon="language" @variant="button" />
        </template>
      );

      assert.dom(".d-select__trigger .d-icon-language").exists();
    });

    test("is named Language, or Languages when it holds several", async function (assert) {
      await render(<template><DSelectLocale /></template>);

      assert.dom(dSelect().combobox()).hasAria("label", "Language");

      await render(<template><DSelectLocale @multiple={{true}} /></template>);

      assert.dom(dSelect().combobox()).hasAria("label", "Languages");
    });
  }
);
